import Foundation
import Postbox
import SwiftSignalKit
import notify

/// Account-local privacy and presentation preferences. These never change server privacy rules or subscriptions.
public struct LocalPrivacyPreferences: Equatable {
    // nil follows the server. A single value makes the two display switches mutually exclusive.
    private(set) var premiumOverride: Bool?
    public var hideOwnPremium: Bool {
        get { self.premiumOverride == false }
        set {
            if newValue { self.premiumOverride = false }
            else if self.hideOwnPremium { self.premiumOverride = nil }
        }
    }
    public var localPremium: Bool {
        get { self.premiumOverride == true }
        set {
            if newValue { self.premiumOverride = true }
            else if self.localPremium { self.premiumOverride = nil }
        }
    }
    public var hideStories: Bool
    public var hideProfileLevel: Bool
    public var hideProfileBalance: Bool
    public var hideWhen: Bool
    /// Suppresses only proactive online-status updates, not activity caused by normal account traffic.
    public var ghostMode: Bool
    public var forceOffline: Bool
    public var suppressReadReceipts: Bool
    public var suppressTyping: Bool
    public var suppressStoryReads: Bool
    public var scheduleMessages: Bool
    public var approximateLastSeenEnabled: Bool
    public var approximatePeerIds: Set<EnginePeer.Id>

    public init(hideOwnPremium: Bool = false, localPremium: Bool = false, hideStories: Bool = false, hideProfileLevel: Bool = false, hideProfileBalance: Bool = false, hideWhen: Bool = false, ghostMode: Bool = false, forceOffline: Bool = false, suppressReadReceipts: Bool = false, suppressTyping: Bool = false, suppressStoryReads: Bool = false, scheduleMessages: Bool = false, approximateLastSeenEnabled: Bool = true, approximatePeerIds: Set<EnginePeer.Id> = []) {
        self.premiumOverride = hideOwnPremium ? false : (localPremium ? true : nil)
        self.hideStories = hideStories
        self.hideProfileLevel = hideProfileLevel
        self.hideProfileBalance = hideProfileBalance
        self.hideWhen = hideWhen
        self.ghostMode = ghostMode
        self.forceOffline = forceOffline
        self.suppressReadReceipts = suppressReadReceipts
        self.suppressTyping = suppressTyping
        self.suppressStoryReads = suppressStoryReads
        self.scheduleMessages = scheduleMessages
        self.approximateLastSeenEnabled = approximateLastSeenEnabled
        self.approximatePeerIds = approximatePeerIds
    }

    /// The local filter applies to the profile header, never to the account's own balance.
    public func shouldHideProfileBalance(accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id?) -> Bool {
        return self.hideProfileBalance && peerId != accountPeerId
    }
}

/// Account-scoped, cached local settings; no network or AccountManager shared-data writes.
public final class LocalPrivacySettings {
    public static let shared = LocalPrivacySettings()

    private final class Entry {
        var value: LocalPrivacyPreferences
        let promise: ValuePromise<LocalPrivacyPreferences>
        var pendingValue: LocalPrivacyPreferences?
        var isEmitting = false
        var presencePeerIds = Set<EnginePeer.Id>()
        let presencePeers = ValuePromise<Set<EnginePeer.Id>>([], ignoreRepeated: true)
        var pendingPresencePeers: Set<EnginePeer.Id>?
        var isEmittingPresencePeers = false
        var sharesPresence: [EnginePeer.Id: Bool] = [:]
        var accountIsPremium: Bool?
        var presentationRevision: Int64 = 0

        init(_ value: LocalPrivacyPreferences) {
            self.value = value
            self.promise = ValuePromise(value, ignoreRepeated: true)
        }
    }

    private var defaults: UserDefaults
    private var notificationName: String?
    private var notificationToken: Int32 = NOTIFY_TOKEN_INVALID
    // Transformations may synchronously inspect another account's current settings.
    private let lock = NSRecursiveLock()
    private var entries: [EnginePeer.Id: Entry] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    deinit {
        if self.notificationToken != NOTIFY_TOKEN_INVALID {
            notify_cancel(self.notificationToken)
        }
    }

    /// Configure before opening accounts in the app and every extension. Only the main app
    /// migrates its previous private defaults; extensions must never overwrite shared policy.
    public func configureSharedDefaults(appGroupIdentifier: String, migrateFrom legacyDefaults: UserDefaults? = nil) {
        self.lock.lock()
        let name = appGroupIdentifier + ".localPrivacy.changed"
        if let currentName = self.notificationName {
            precondition(currentName == name)
            self.lock.unlock()
            return
        }
        guard let defaults = UserDefaults(suiteName: appGroupIdentifier) else {
            preconditionFailure("Local privacy requires the shared app group")
        }
        if let legacyDefaults {
            for (key, value) in legacyDefaults.dictionaryRepresentation() where key.hasPrefix("localPrivacy.v1.") {
                if defaults.object(forKey: key) == nil {
                    defaults.set(value, forKey: key)
                }
            }
            defaults.synchronize()
        }
        self.defaults = defaults
        self.notificationName = name
        let status = notify_register_dispatch(name, &self.notificationToken, DispatchQueue(label: "LocalPrivacySettings"), { [weak self] _ in
            self?.reloadSharedPreferences()
        })
        precondition(status == NOTIFY_STATUS_OK, "Cannot observe local privacy changes: \(status)")
        self.lock.unlock()
        self.reloadSharedPreferences()
        notify_post(name)
    }

    private func reloadSharedPreferences() {
        self.lock.lock()
        self.defaults.synchronize()
        var changed: [Entry] = []
        for (id, entry) in self.entries {
            let value = self.loadPreferences(id)
            if entry.value != value {
                entry.value = value
                entry.presentationRevision &+= 1
                entry.pendingValue = value
                changed.append(entry)
            }
        }
        self.lock.unlock()
        for entry in changed {
            self.publishPreferences(entry)
        }
    }

    private func key(_ id: EnginePeer.Id) -> String {
        return "localPrivacy.v1.\(id.toInt64())"
    }

    private func entry(_ id: EnginePeer.Id) -> Entry {
        if let entry = self.entries[id] {
            return entry
        }
        let entry = Entry(self.loadPreferences(id))
        self.entries[id] = entry
        return entry
    }

    private func loadPreferences(_ id: EnginePeer.Id) -> LocalPrivacyPreferences {
        let stored = self.defaults.dictionary(forKey: self.key(id)) ?? [:]
        let ids = (stored["approximatePeerIds"] as? [String] ?? []).compactMap { value -> EnginePeer.Id? in
            // PeerId packs a 56-bit identifier and a 3-bit namespace. Ignore damaged defaults
            // rather than passing out-of-range bit patterns into its asserting initializer.
            guard let value = Int64(value), value >= 0, UInt64(value) >> 59 == 0 else { return nil }
            return EnginePeer.Id(value)
        }
        return LocalPrivacyPreferences(
            hideOwnPremium: stored["hideOwnPremium"] as? Bool ?? false,
            localPremium: stored["localPremium"] as? Bool ?? false,
            hideStories: stored["hideStories"] as? Bool ?? false,
            hideProfileLevel: stored["hideProfileLevel"] as? Bool ?? false,
            hideProfileBalance: stored["hideProfileBalance"] as? Bool ?? false,
            hideWhen: stored["hideWhen"] as? Bool ?? false,
            // This deliberately does not import legacy, broader Ghost Mode preferences.
            ghostMode: stored["suppressProactiveOnlineStatus"] as? Bool ?? false,
            forceOffline: stored["forceOffline"] as? Bool ?? false,
            suppressReadReceipts: stored["suppressReadReceipts"] as? Bool ?? false,
            suppressTyping: stored["suppressTyping"] as? Bool ?? false,
            suppressStoryReads: stored["suppressStoryReads"] as? Bool ?? false,
            scheduleMessages: stored["scheduleMessages"] as? Bool ?? false,
            // Older installs applied the list unconditionally. Never expose a saved list on upgrade.
            approximateLastSeenEnabled: stored["approximateLastSeenEnabled"] as? Bool ?? true,
            approximatePeerIds: Set(ids)
        )
    }

    public func current(accountPeerId: EnginePeer.Id) -> LocalPrivacyPreferences {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entry(accountPeerId).value
    }

    public func update(accountPeerId: EnginePeer.Id, _ f: (inout LocalPrivacyPreferences) -> Void) {
        self.lock.lock()
        let entry = self.entry(accountPeerId)
        var value = entry.value
        f(&value)
        guard value != entry.value else {
            self.lock.unlock()
            return
        }
        entry.value = value
        entry.presentationRevision &+= 1
        self.defaults.set([
            "hideOwnPremium": value.hideOwnPremium,
            "localPremium": value.localPremium,
            "hideStories": value.hideStories,
            "hideProfileLevel": value.hideProfileLevel,
            "hideProfileBalance": value.hideProfileBalance,
            "hideWhen": value.hideWhen,
            "suppressProactiveOnlineStatus": value.ghostMode,
            "forceOffline": value.forceOffline,
            "suppressReadReceipts": value.suppressReadReceipts,
            "suppressTyping": value.suppressTyping,
            "suppressStoryReads": value.suppressStoryReads,
            "scheduleMessages": value.scheduleMessages,
            "approximateLastSeenEnabled": value.approximateLastSeenEnabled,
            "approximatePeerIds": value.approximatePeerIds.map { String($0.toInt64()) }.sorted()
        ] as [String: Any], forKey: self.key(accountPeerId))
        entry.pendingValue = value
        if let notificationName = self.notificationName {
            self.defaults.synchronize()
            notify_post(notificationName)
        }
        self.lock.unlock()
        self.publishPreferences(entry)
    }

    private func publishPreferences(_ entry: Entry) {
        self.lock.lock()
        if entry.isEmitting {
            self.lock.unlock()
            return
        }
        entry.isEmitting = true
        self.lock.unlock()

        // Never call observers under the settings lock. Serialize each account's notifications,
        // including reentrant updates; concurrent updates may coalesce to the latest value.
        while true {
            self.lock.lock()
            guard let next = entry.pendingValue else {
                entry.isEmitting = false
                self.lock.unlock()
                break
            }
            entry.pendingValue = nil
            self.lock.unlock()
            entry.promise.set(next)
            if next.hideOwnPremium { self.publishPresencePeers(entry) }
        }
    }

    public func signal(accountPeerId: EnginePeer.Id) -> Signal<LocalPrivacyPreferences, NoError> {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entry(accountPeerId).promise.get()
    }

    func presencePeerIds(accountPeerId: EnginePeer.Id) -> Signal<Set<EnginePeer.Id>, NoError> {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entry(accountPeerId).presencePeers.get()
    }

    func observedPresencePeerIds(accountPeerId: EnginePeer.Id) -> Set<EnginePeer.Id> {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entry(accountPeerId).presencePeerIds
    }

    private func publishPresencePeers(_ entry: Entry) {
        self.lock.lock()
        entry.pendingPresencePeers = entry.presencePeerIds
        guard !entry.isEmittingPresencePeers else {
            self.lock.unlock()
            return
        }
        entry.isEmittingPresencePeers = true
        self.lock.unlock()
        while true {
            self.lock.lock()
            guard let peers = entry.pendingPresencePeers else {
                entry.isEmittingPresencePeers = false
                self.lock.unlock()
                break
            }
            entry.pendingPresencePeers = nil
            self.lock.unlock()
            entry.presencePeers.set(peers)
        }
    }

    func updatePresencePrivacy(accountPeerId: EnginePeer.Id, accountIsPremium: Bool?, sharesPresence: [EnginePeer.Id: Bool]) -> Set<EnginePeer.Id> {
        self.lock.lock()
        defer { self.lock.unlock() }
        let entry = self.entry(accountPeerId)
        let changed = entry.presencePeerIds.filter {
            (entry.accountIsPremium == false || entry.sharesPresence[$0] == true) != (accountIsPremium == false || sharesPresence[$0] == true)
        }
        entry.accountIsPremium = accountIsPremium
        entry.sharesPresence = sharesPresence
        if !changed.isEmpty { entry.presentationRevision &+= 1 }
        return Set(changed)
    }

    func presentationRevision(accountPeerId: EnginePeer.Id) -> Int64 {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entry(accountPeerId).presentationRevision
    }

    func presentation(_ presence: TelegramUserPresence, accountPeerId: EnginePeer.Id, peerId: EnginePeer.Id, timestamp: Int32) -> LocalPrivacyPresence {
        self.lock.lock()
        let entry = self.entry(accountPeerId)
        let preferences = entry.value
        var emitPeers = false
        if peerId != accountPeerId, peerId.namespace == Namespaces.Peer.CloudUser, entry.presencePeerIds.insert(peerId).inserted {
            emitPeers = preferences.hideOwnPremium
        }
        // Until real account privacy and any required membership are known, do not briefly expose
        // Premium-only precise timestamps on a cold launch. Allowed peers resolve independently.
        let reciprocal = preferences.hideOwnPremium && peerId != accountPeerId && entry.accountIsPremium != false && entry.sharesPresence[peerId] != true
        self.lock.unlock()
        if emitPeers { self.publishPresencePeers(entry) }
        return localPrivacyPresence(presence, preferences: preferences, peerId: peerId, timestamp: timestamp, reciprocal: reciprocal)
    }
}

/// A UI value that deliberately cannot be written back as a PeerPresence.
public struct LocalPrivacyPresence: Equatable {
    public let status: UserPresenceStatus
    public let lastActivity: Int32
}

/// Only a dated, observed activity can open the native 30-second online window. A server
/// `.present(until:)` expiry is not an activity, nor is reading a cached profile/presence.
public func userPresenceActivityUntil(lastActivity: Int32, relativeTo timestamp: Int32) -> Int32? {
    let age = Int64(timestamp) - Int64(lastActivity)
    guard lastActivity > 0, age >= 0, age <= 30 else {
        return nil
    }
    return Int32(clamping: Int64(lastActivity) + 30)
}

func localPrivacyPresence(_ presence: TelegramUserPresence, preferences: LocalPrivacyPreferences, peerId: EnginePeer.Id, timestamp: Int32, reciprocal: Bool = false) -> LocalPrivacyPresence {
    let selected = preferences.approximateLastSeenEnabled && preferences.approximatePeerIds.contains(peerId)
    let approximate = selected || reciprocal
    let suppressHidden = selected || preferences.hideWhen
    guard approximate || preferences.hideWhen else {
        return LocalPrivacyPresence(status: presence.status, lastActivity: presence.lastActivity)
    }
    var status: UserPresenceStatus
    switch presence.status {
    case let .present(until) where approximate:
        status = localApproximatePresenceStatus(since: until, timestamp: timestamp, isHidden: reciprocal && !suppressHidden)
    case let .recently(isHidden):
        status = .recently(isHidden: isHidden && !suppressHidden)
    case let .lastWeek(isHidden):
        status = .lastWeek(isHidden: isHidden && !suppressHidden)
    case let .lastMonth(isHidden):
        status = .lastMonth(isHidden: isHidden && !suppressHidden)
    default:
        status = presence.status
    }
    if approximate, presence.lastActivity > 0, presence.lastActivity <= timestamp {
        let activityStatus = localApproximatePresenceStatus(since: presence.lastActivity, timestamp: timestamp, isHidden: reciprocal && !suppressHidden)
        if activityStatus > status { status = activityStatus }
    }
    return LocalPrivacyPresence(status: status, lastActivity: presence.lastActivity)
}

private func localApproximatePresenceStatus(since activity: Int32, timestamp: Int32, isHidden: Bool) -> UserPresenceStatus {
    let age = max(Int64(0), Int64(timestamp) - Int64(activity))
    if age <= 3 * 24 * 60 * 60 {
        return .recently(isHidden: isHidden)
    } else if age <= 7 * 24 * 60 * 60 {
        return .lastWeek(isHidden: isHidden)
    } else if age <= 30 * 24 * 60 * 60 {
        return .lastMonth(isHidden: isHidden)
    } else {
        return .none
    }
}
