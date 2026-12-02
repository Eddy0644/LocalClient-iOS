import XCTest
@testable import TelegramCore

final class GhostModePresenceTests: XCTestCase {
    func testNormalForegroundAndBackgroundStatusTransitions() {
        var policy = AccountPresencePolicy()
        let preferences = GhostModePreferences()
        XCTAssertNil(policy.update(shouldKeepOnline: false, preferences: preferences))
        XCTAssertEqual(policy.update(shouldKeepOnline: true, preferences: preferences), true)
        XCTAssertNil(policy.update(shouldKeepOnline: true, preferences: preferences))
        XCTAssertEqual(policy.update(shouldKeepOnline: false, preferences: preferences), false)
    }

    func testHidingOnlineImmediatelyClearsExistingPresenceAndRestoresWhenDisabled() {
        var policy = AccountPresencePolicy()
        var preferences = GhostModePreferences()
        XCTAssertEqual(policy.update(shouldKeepOnline: true, preferences: preferences), true)
        preferences.dontSendOnline = true
        XCTAssertEqual(policy.update(shouldKeepOnline: true, preferences: preferences), false)
        XCTAssertFalse(policy.shouldSendOnline)
        XCTAssertNil(policy.update(shouldKeepOnline: true, preferences: preferences))
        preferences.dontSendOnline = false
        XCTAssertEqual(policy.update(shouldKeepOnline: true, preferences: preferences), true)
    }

    func testColdStartWithHiddenOnlineSendsOfflineEvenWithoutForegroundTransition() {
        for isActive in [false, true] {
            var policy = AccountPresencePolicy()
            var preferences = GhostModePreferences()
            preferences.dontSendOnline = true
            XCTAssertEqual(policy.update(shouldKeepOnline: isActive, preferences: preferences), false)
            XCTAssertFalse(policy.shouldSendOnline)
        }
    }

    func testDisablingAutoOfflineRestoresOnlineButNeverOverridesHiddenOnline() {
        for hideOnline in [false, true] {
            var policy = AccountPresencePolicy()
            var preferences = GhostModePreferences()
            preferences.dontSendOnline = hideOnline
            preferences.goOfflineAutomatically = true
            _ = policy.update(shouldKeepOnline: true, preferences: preferences)
            preferences.goOfflineAutomatically = false
            XCTAssertEqual(policy.update(shouldKeepOnline: true, preferences: preferences), hideOnline ? nil : true)
        }
    }

    func testReadAndTypingOptionsDoNotChangePresencePolicy() {
        var policy = AccountPresencePolicy()
        var preferences = GhostModePreferences()
        _ = policy.update(shouldKeepOnline: true, preferences: preferences)
        preferences.dontReadMessages = true
        preferences.dontReadStories = true
        preferences.dontSendTyping = true
        XCTAssertNil(policy.update(shouldKeepOnline: true, preferences: preferences))
        XCTAssertTrue(policy.shouldSendOnline)
    }
}
