import XCTest
import Postbox
import TelegramCore
@testable import TelegramStringFormatting
@testable import PeerPresenceStatusManager

final class PresenceActivityTests: XCTestCase {
    func testRelativeStatusAndRefreshShareTheNativeActivityDeadline() {
        let now: Int32 = 1700000000
        let raw = TelegramUserPresence(status: .recently(isHidden: false), lastActivity: now)
        for offset: Int32 in [0, 29, 30] {
            guard case let .online(until) = relativeUserPresenceStatus(EnginePeer.Presence(raw), relativeTo: now + offset) else {
                XCTFail("activity must stay online through the native deadline")
                continue
            }
            XCTAssertEqual(until, now + 30)
            XCTAssertEqual(userPresenceStringRefreshTimeout(raw, relativeTo: now + offset), Double(31 - offset))
            XCTAssertEqual(suggestedUserPresenceStringRefreshTimeout(EnginePeer.Presence(raw), relativeTo: now + offset, isOnline: nil), Double(31 - offset))
        }
        guard case .recently = relativeUserPresenceStatus(EnginePeer.Presence(raw), relativeTo: now + 31) else {
            return XCTFail("expired activity must return to recently")
        }
        XCTAssertEqual(userPresenceStringRefreshTimeout(raw, relativeTo: now + 31), .infinity)
        XCTAssertEqual(suggestedUserPresenceStringRefreshTimeout(EnginePeer.Presence(raw), relativeTo: now + 31, isOnline: nil), .infinity)
        let renewed = TelegramUserPresence(status: raw.status, lastActivity: now + 20)
        guard case let .online(until) = relativeUserPresenceStatus(EnginePeer.Presence(renewed), relativeTo: now + 31) else {
            return XCTFail("new real activity must renew online")
        }
        XCTAssertEqual(until, now + 50)
        XCTAssertEqual(userPresenceStringRefreshTimeout(renewed, relativeTo: now + 31), 20)
        XCTAssertEqual(suggestedUserPresenceStringRefreshTimeout(EnginePeer.Presence(renewed), relativeTo: now + 31, isOnline: nil), 20)
    }

    func testFutureMissingAndExtremeActivityDoNotCreateOnlineWindows() {
        let now: Int32 = 1700000000
        for activity: Int32 in [0, -1, Int32.min, Int32.max, now + 1, now - 31] {
            let raw = TelegramUserPresence(status: .recently(isHidden: false), lastActivity: activity)
            guard case .recently = relativeUserPresenceStatus(EnginePeer.Presence(raw), relativeTo: now) else {
                XCTFail("invalid/stale activity \(activity) created online")
                continue
            }
            XCTAssertEqual(userPresenceStringRefreshTimeout(raw, relativeTo: now), .infinity)
            XCTAssertEqual(suggestedUserPresenceStringRefreshTimeout(EnginePeer.Presence(raw), relativeTo: now, isOnline: nil), .infinity)
        }
        let end = TelegramUserPresence(status: .recently(isHidden: false), lastActivity: Int32.max - 1)
        XCTAssertEqual(userPresenceStringRefreshTimeout(end, relativeTo: Int32.max), 1)
        XCTAssertEqual(suggestedUserPresenceStringRefreshTimeout(EnginePeer.Presence(end), relativeTo: Int32.max, isOnline: nil), 1)
        let exact = TelegramUserPresence(status: .present(until: now + 100), lastActivity: 0)
        guard case let .online(until) = relativeUserPresenceStatus(EnginePeer.Presence(exact), relativeTo: now) else {
            return XCTFail("unselected precise server presence must remain exact")
        }
        XCTAssertEqual(until, now + 100)
        XCTAssertEqual(userPresenceStringRefreshTimeout(exact, relativeTo: now), 101)
        XCTAssertEqual(suggestedUserPresenceStringRefreshTimeout(EnginePeer.Presence(exact), relativeTo: now, isOnline: nil), 101)
    }

    func testSelectedPrecisePresenceUsesExplicitClockAndReversiblePolicy() throws {
        let account = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000201))
        let peer = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000202))
        let settings = LocalPrivacySettings.shared
        let previous = settings.current(accountPeerId: account)
        defer { settings.update(accountPeerId: account) { $0 = previous } }
        settings.update(accountPeerId: account) { $0 = LocalPrivacyPreferences(approximatePeerIds: [peer]) }
        let now: Int32 = 1700000000
        let raw = TelegramUserPresence(status: .present(until: Int32.max), lastActivity: now)
        let scoped = try XCTUnwrap(raw.withLocalPresentationContext(accountPeerId: account, peerId: peer) as? TelegramUserPresence)
        XCTAssertEqual(userPresenceStringRefreshTimeout(scoped, relativeTo: now), 31)
        XCTAssertEqual(userPresenceStringRefreshTimeout(scoped, relativeTo: now + 30), 1)
        XCTAssertEqual(userPresenceStringRefreshTimeout(scoped, relativeTo: now + 31), .infinity)
        settings.update(accountPeerId: account) { $0.approximatePeerIds = [] }
        XCTAssertEqual(userPresenceStringRefreshTimeout(scoped, relativeTo: now), Double(Int64(Int32.max) - Int64(now) + 1))
        XCTAssertEqual(raw.status, .present(until: Int32.max))
        XCTAssertEqual(raw.lastActivity, now)
    }

    func testVisibleRowTimerExpiresAndCanBeArmedForTheNextRealActivity() {
        let expired = self.expectation(description: "native activity deadline refresh")
        let renewed = self.expectation(description: "next dated activity refresh")
        var refreshCount = 0
        let manager = PeerPresenceStatusManager(update: {
            refreshCount += 1
            if refreshCount == 1 {
                expired.fulfill()
            } else if refreshCount == 2 {
                renewed.fulfill()
            } else {
                XCTFail("an expired native activity window must not keep polling")
            }
        })
        let now = Int32(Date().timeIntervalSince1970)
        let presence = EnginePeer.Presence(status: .recently(isHidden: false), lastActivity: now - 30)
        manager.reset(presence: presence)
        self.wait(for: [expired], timeout: 2.0)
        let afterExpiry = Int32(Date().timeIntervalSince1970)
        guard case .recently = relativeUserPresenceStatus(presence, relativeTo: afterExpiry) else {
            return XCTFail("the scheduled refresh must observe the activity as expired")
        }
        manager.reset(presence: presence)
        let nextActivity = EnginePeer.Presence(status: .recently(isHidden: false), lastActivity: afterExpiry - 30)
        manager.reset(presence: nextActivity)
        self.wait(for: [renewed], timeout: 2.0)
        XCTAssertEqual(refreshCount, 2)
    }
}
