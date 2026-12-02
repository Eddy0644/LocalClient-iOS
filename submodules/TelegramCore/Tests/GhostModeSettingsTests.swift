import Foundation
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

final class GhostModeSettingsTests: XCTestCase {
    private let account = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991002001))
    private let other = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991002002))

    func testEveryIndependentCombinationPersistsAndCountsWithoutPresets() throws {
        let suite = "GhostModeSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GhostModeSettings(defaults: defaults)
        XCTAssertEqual(store.current(accountPeerId: self.account), GhostModePreferences())
        for mask in 0 ..< 32 {
            let expected = GhostModePreferences(dontReadMessages: mask & 1 != 0, dontReadStories: mask & 2 != 0, dontSendOnline: mask & 4 != 0, dontSendTyping: mask & 8 != 0, goOfflineAutomatically: mask & 16 != 0)
            store.update(accountPeerId: self.account) { $0 = expected }
            let relaunchedExtension = GhostModeSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
            XCTAssertEqual(relaunchedExtension.current(accountPeerId: self.account), expected)
            XCTAssertEqual(relaunchedExtension.current(accountPeerId: self.account).enabledCount, mask.nonzeroBitCount)
            XCTAssertEqual(relaunchedExtension.current(accountPeerId: self.other), GhostModePreferences())
        }
    }

    func testLiveSignalSerializesReentrantUpdatesAndOnlyChangesItsAccount() throws {
        let suite = "GhostModeSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GhostModeSettings(defaults: defaults)
        var counts: [Int] = []
        var otherCounts: [Int] = []
        let otherSubscription = store.signal(accountPeerId: self.other).start(next: { otherCounts.append($0.enabledCount) })
        let subscription = store.signal(accountPeerId: self.account).start(next: { value in
            counts.append(value.enabledCount)
            if value.dontReadMessages && !value.dontSendTyping {
                store.update(accountPeerId: self.account) { $0.dontSendTyping = true }
            }
        })
        defer { subscription.dispose(); otherSubscription.dispose() }
        store.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        store.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        XCTAssertEqual(counts, [0, 1, 2])
        XCTAssertEqual(otherCounts, [0])
        XCTAssertTrue(store.current(accountPeerId: self.account).dontSendTyping)
    }

    func testAppAndAlreadyRunningExtensionShareLivePolicy() throws {
        let suite = "GhostModeSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = GhostModeSettings(defaults: defaults, observesExternalChanges: true)
        let ext = GhostModeSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), observesExternalChanges: true)
        let changed = expectation(description: "extension observes shared policy")
        let subscription = ext.signal(accountPeerId: self.account).start(next: { value in
            if value.dontReadMessages && value.dontReadStories { changed.fulfill() }
        })
        defer { subscription.dispose() }
        app.update(accountPeerId: self.account) { $0.dontReadMessages = true; $0.dontReadStories = true }
        wait(for: [changed], timeout: 2.0)
        XCTAssertTrue(ext.current(accountPeerId: self.account).dontReadMessages)
        XCTAssertEqual(ext.current(accountPeerId: self.other).enabledCount, 0)
    }
}
