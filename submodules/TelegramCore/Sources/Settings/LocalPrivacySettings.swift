import Foundation
import Postbox
import SwiftSignalKit

/// Device-local presentation preferences. These never change Telegram's server-side privacy or subscription state.
public struct LocalPrivacyPreferences: Equatable {
    public var hideOwnPremium: Bool
    public var hideWhen: Bool
    public var approximatePeerIds: Set<EnginePeer.Id>

    public init(hideOwnPremium: Bool = false, hideWhen: Bool = false, approximatePeerIds: Set<EnginePeer.Id> = []) {
        self.hideOwnPremium = hideOwnPremium
        self.hideWhen = hideWhen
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
        self.defaults.set([
            "hideOwnPremium": value.hideOwnPremium,
            "hideWhen": value.hideWhen,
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
        }
    }

    public func signal(accountPeerId: EnginePeer.Id) -> Signal<LocalPrivacyPreferences, NoError> {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entry(accountPeerId).promise.get()
    }
}

/// A UI value that deliberately cannot be written back as a PeerPresence.
public struct LocalPrivacyPresence: Equatable {
    public let status: UserPresenceStatus
    public let lastActivity: Int32
}

func localPrivacyPresence(_ presence: TelegramUserPresence, preferences: LocalPrivacyPreferences, peerId: EnginePeer.Id, timestamp: Int32) -> LocalPrivacyPresence {
    let approximate = preferences.approximatePeerIds.contains(peerId)
    guard approximate || preferences.hideWhen else {
        return LocalPrivacyPresence(status: presence.status, lastActivity: presence.lastActivity)
    }
    let status: UserPresenceStatus
    switch presence.status {
    case let .present(until) where approximate:
        let age = max(Int64(0), Int64(timestamp) - Int64(until))
        if age <= 3 * 24 * 60 * 60 {
            status = .recently(isHidden: false)
        } else if age <= 7 * 24 * 60 * 60 {
            status = .lastWeek(isHidden: false)
        } else if age <= 30 * 24 * 60 * 60 {
            status = .lastMonth(isHidden: false)
        } else {
            status = .none
        }
    case .recently:
        status = .recently(isHidden: false)
    case .lastWeek:
        status = .lastWeek(isHidden: false)
    case .lastMonth:
        status = .lastMonth(isHidden: false)
    default:
        status = presence.status
    }
    let lastActivity = approximate ? 0 : presence.lastActivity
    return LocalPrivacyPresence(status: status, lastActivity: lastActivity)
}
