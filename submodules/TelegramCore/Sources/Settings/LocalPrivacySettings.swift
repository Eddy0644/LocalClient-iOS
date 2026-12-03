import Foundation
import Postbox
import SwiftSignalKit

/// Account-local privacy and presentation preferences. These never change server privacy rules or subscriptions.
public struct LocalPrivacyPreferences: Equatable {
    public var hideOwnPremium: Bool
    public var hideWhen: Bool
    /// Suppresses only proactive online-status updates, not activity caused by normal account traffic.
    public var ghostMode: Bool
    public var approximatePeerIds: Set<EnginePeer.Id>

    public init(hideOwnPremium: Bool = false, hideWhen: Bool = false, ghostMode: Bool = false, approximatePeerIds: Set<EnginePeer.Id> = []) {
        self.hideOwnPremium = hideOwnPremium
        self.hideWhen = hideWhen
        self.ghostMode = ghostMode
        self.approximatePeerIds = approximatePeerIds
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

    private let defaults: UserDefaults
    // Transformations may synchronously inspect another account's current settings.
    private let lock = NSRecursiveLock()
    private var entries: [EnginePeer.Id: Entry] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ id: EnginePeer.Id) -> String {
        return "localPrivacy.v1.\(id.toInt64())"
    }

    private func entry(_ id: EnginePeer.Id) -> Entry {
        if let entry = self.entries[id] {
            return entry
        }
        let stored = self.defaults.dictionary(forKey: self.key(id)) ?? [:]
        let ids = (stored["approximatePeerIds"] as? [String] ?? []).compactMap { value -> EnginePeer.Id? in
            // PeerId packs a 56-bit identifier and a 3-bit namespace. Ignore damaged defaults
            // rather than passing out-of-range bit patterns into its asserting initializer.
            guard let value = Int64(value), value >= 0, UInt64(value) >> 59 == 0 else { return nil }
            return EnginePeer.Id(value)
        }
        let entry = Entry(LocalPrivacyPreferences(
            hideOwnPremium: stored["hideOwnPremium"] as? Bool ?? false,
            hideWhen: stored["hideWhen"] as? Bool ?? false,
            // This deliberately does not import legacy, broader Ghost Mode preferences.
            ghostMode: stored["suppressProactiveOnlineStatus"] as? Bool ?? false,
            approximatePeerIds: Set(ids)
        ))
        self.entries[id] = entry
        return entry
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
            "hideWhen": value.hideWhen,
            "suppressProactiveOnlineStatus": value.ghostMode,
            "approximatePeerIds": value.approximatePeerIds.map { String($0.toInt64()) }.sorted()
        ] as [String: Any], forKey: self.key(accountPeerId))
        entry.pendingValue = value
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
    let selected = preferences.approximatePeerIds.contains(peerId)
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
