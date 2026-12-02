import Foundation
import CoreFoundation
import Postbox
import SwiftSignalKit

/// Device-local, independent controls for outgoing Telegram presence and receipts.
public struct GhostModePreferences: Equatable {
    public var dontReadMessages: Bool
    public var dontReadStories: Bool
    public var dontSendOnline: Bool
    public var dontSendTyping: Bool
    public var goOfflineAutomatically: Bool

    public init(dontReadMessages: Bool = false, dontReadStories: Bool = false, dontSendOnline: Bool = false, dontSendTyping: Bool = false, goOfflineAutomatically: Bool = false) {
        self.dontReadMessages = dontReadMessages
        self.dontReadStories = dontReadStories
        self.dontSendOnline = dontSendOnline
        self.dontSendTyping = dontSendTyping
        self.goOfflineAutomatically = goOfflineAutomatically
    }

    public var enabledCount: Int {
        return (self.dontReadMessages ? 1 : 0) + (self.dontReadStories ? 1 : 0) + (self.dontSendOnline ? 1 : 0) + (self.dontSendTyping ? 1 : 0) + (self.goOfflineAutomatically ? 1 : 0)
    }
}

public final class GhostModeSettings {
    public static let shared = GhostModeSettings(defaults: GhostModeSettings.sharedDefaults(), observesExternalChanges: true)

    private final class Entry {
        var value: GhostModePreferences
        let promise: ValuePromise<GhostModePreferences>
        var pendingValue: GhostModePreferences?
        var isEmitting = false

        init(_ value: GhostModePreferences) {
            self.value = value
            self.promise = ValuePromise(value, ignoreRepeated: true)
        }
    }

    private static let notification = "org.telegram.localGhostMode.changed" as CFString
    private let defaults: UserDefaults
    private let observesExternalChanges: Bool
    private let lock = NSRecursiveLock()
    private var entries: [PeerId: Entry] = [:]

    private static func sharedDefaults() -> UserDefaults {
        // Extensions have the containing application's identifier plus one suffix, exactly
        // as the notification/share/Siri bootstraps derive their App Group.
        var identifier = Bundle.main.bundleIdentifier ?? "Telegram"
        if Bundle.main.bundleURL.pathExtension == "appex", let dot = identifier.lastIndex(of: ".") {
            identifier = String(identifier[..<dot])
        }
        return UserDefaults(suiteName: "group.\(identifier)")!
    }

    init(defaults: UserDefaults, observesExternalChanges: Bool = false) {
        self.defaults = defaults
        self.observesExternalChanges = observesExternalChanges
        if observesExternalChanges {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(), { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<GhostModeSettings>.fromOpaque(observer).takeUnretainedValue().reload()
            }, Self.notification, nil, .deliverImmediately)
        }
    }

    deinit {
        if self.observesExternalChanges {
            CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
        }
    }

    private func key(_ id: PeerId) -> String {
        return "ghostMode.v1.\(id.toInt64())"
    }

    private func read(_ id: PeerId) -> GhostModePreferences {
        let value = self.defaults.dictionary(forKey: self.key(id)) ?? [:]
        return GhostModePreferences(dontReadMessages: value["dontReadMessages"] as? Bool ?? false, dontReadStories: value["dontReadStories"] as? Bool ?? false, dontSendOnline: value["dontSendOnline"] as? Bool ?? false, dontSendTyping: value["dontSendTyping"] as? Bool ?? false, goOfflineAutomatically: value["goOfflineAutomatically"] as? Bool ?? false)
    }

    private func entry(_ id: PeerId) -> Entry {
        if let entry = self.entries[id] { return entry }
        let entry = Entry(self.read(id))
        self.entries[id] = entry
        return entry
    }

    public func current(accountPeerId: PeerId) -> GhostModePreferences {
        self.lock.lock()
        defer { self.lock.unlock() }
        // Active processes receive shared-domain invalidations below; a newly launched
        // extension loads the App Group on its first access, never main-app defaults.
        return self.entry(accountPeerId).value
    }

    public func update(accountPeerId: PeerId, _ f: (inout GhostModePreferences) -> Void) {
        self.lock.lock()
        var value = self.read(accountPeerId)
        let previous = value
        f(&value)
        if value == previous {
            self.lock.unlock()
            return
        }
        self.defaults.set(["dontReadMessages": value.dontReadMessages, "dontReadStories": value.dontReadStories, "dontSendOnline": value.dontSendOnline, "dontSendTyping": value.dontSendTyping, "goOfflineAutomatically": value.goOfflineAutomatically], forKey: self.key(accountPeerId))
        // Flush before notifying another process, otherwise its first request can race the
        // preference daemon and use the old policy.
        self.defaults.synchronize()
        self.lock.unlock()
        self.publish(accountPeerId)
        if self.observesExternalChanges {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(rawValue: Self.notification), nil, nil, true)
        }
    }

    private func publish(_ id: PeerId) {
        self.lock.lock()
        let value = self.read(id)
        let entry = self.entry(id)
        guard value != entry.value else {
            self.lock.unlock()
            return
        }
        entry.value = value
        entry.pendingValue = value
        if entry.isEmitting {
            self.lock.unlock()
            return
        }
        entry.isEmitting = true
        self.lock.unlock()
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

    private func reload() {
        self.lock.lock()
        self.defaults.synchronize()
        let ids = Array(self.entries.keys)
        self.lock.unlock()
        for id in ids {
            self.publish(id)
        }
    }

    public func signal(accountPeerId: PeerId) -> Signal<GhostModePreferences, NoError> {
        self.lock.lock()
        let entry = self.entry(accountPeerId)
        self.lock.unlock()
        return entry.promise.get()
    }
}

/// Keep authoritative Postbox read markers untouched while ghost reading. There is no
/// synthetic local read watermark to accidentally flush after disabling the option.
func ghostModePreventsReading(transaction: Transaction) -> Bool {
    guard let state = transaction.getState() as? AuthorizedAccountState else { return false }
    return GhostModeSettings.shared.current(accountPeerId: state.peerId).dontReadMessages
}
