import Foundation
import Dispatch
import XCTest
import Postbox
import SwiftSignalKit
@testable import TelegramCore

final class LocalPrivacySettingsTests: XCTestCase {
    private let accountId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000001))
    private let otherAccountId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000002))
    private let peerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000003))

    private func encoded(_ value: PostboxCoding) -> Data {
        let encoder = PostboxEncoder()
        value.encode(encoder)
        return encoder.makeData()
    }

    private func user(id: PeerId, flags: UserInfoFlags) -> TelegramUser {
        return TelegramUser(id: id, accessHash: nil, firstName: "Account", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: flags, emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    }

    func testExactPresenceBinsAtBoundariesAndExtremeTimestamps() {
        let now: Int32 = 2000000000
        let day: Int32 = 24 * 60 * 60
        let preferences = LocalPrivacyPreferences(approximatePeerIds: [self.peerId])
        let cases: [(Int32, UserPresenceStatus)] = [
            (now + 60, .recently(isHidden: false)),
            (now, .recently(isHidden: false)),
            (now - 3 * day, .recently(isHidden: false)),
            (now - 3 * day - 1, .lastWeek(isHidden: false)),
            (now - 7 * day, .lastWeek(isHidden: false)),
            (now - 7 * day - 1, .lastMonth(isHidden: false)),
            (now - 30 * day, .lastMonth(isHidden: false)),
            (now - 30 * day - 1, .none),
            (Int32.min, .none),
            (Int32.max, .recently(isHidden: false))
        ]
        for (until, expected) in cases {
            let raw = TelegramUserPresence(status: .present(until: until), lastActivity: 0)
            let output = localPrivacyPresence(raw, preferences: preferences, peerId: self.peerId, timestamp: now)
            XCTAssertEqual(output.status, expected, "until=\(until)")
            XCTAssertEqual(output.lastActivity, 0)
            XCTAssertEqual(raw.status, .present(until: until))
            XCTAssertEqual(raw.lastActivity, 0)
        }
    }

    func testApproximateServerBinsPreserveStaleActivityWithoutPrompt() {
        let cases: [(UserPresenceStatus, UserPresenceStatus)] = [
            (.recently(isHidden: true), .recently(isHidden: false)),
            (.lastWeek(isHidden: true), .lastWeek(isHidden: false)),
            (.lastMonth(isHidden: true), .lastMonth(isHidden: false)),
            (.none, .none)
        ]
        for (input, expected) in cases {
            let raw = TelegramUserPresence(status: input, lastActivity: 1)
            let output = localPrivacyPresence(raw, preferences: LocalPrivacyPreferences(approximatePeerIds: [self.peerId]), peerId: self.peerId, timestamp: 2000000000)
            XCTAssertEqual(output.status, expected)
            XCTAssertEqual(output.lastActivity, 1)
            XCTAssertEqual(raw.status, input)
        }
    }

    func testHideWhenIsIndependentAndDoesNotAlterActualPresence() {
        let preferences = LocalPrivacyPreferences(hideWhen: true)
        let online = TelegramUserPresence(status: .present(until: 2000000100), lastActivity: 2000000000)
        XCTAssertEqual(localPrivacyPresence(online, preferences: preferences, peerId: self.peerId, timestamp: 2000000000), LocalPrivacyPresence(status: online.status, lastActivity: online.lastActivity))
        let hidden = TelegramUserPresence(status: .recently(isHidden: true), lastActivity: 2000000000)
        let output = localPrivacyPresence(hidden, preferences: preferences, peerId: self.peerId, timestamp: 2000000000)
        XCTAssertEqual(output.status, .recently(isHidden: false))
        XCTAssertEqual(output.lastActivity, hidden.lastActivity)
        XCTAssertEqual(localPrivacyPresence(hidden, preferences: LocalPrivacyPreferences(), peerId: self.peerId, timestamp: 2000000000).status, hidden.status)
    }

    func testPersistenceAccountIsolationAndSerializedReentrantSignals() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = LocalPrivacySettings(defaults: defaults)
        XCTAssertEqual(settings.current(accountPeerId: self.accountId), LocalPrivacyPreferences())
        var values: [LocalPrivacyPreferences] = []
        let first = settings.signal(accountPeerId: self.accountId).start(next: { value in
            if value.hideOwnPremium && !value.hideWhen {
                settings.update(accountPeerId: self.accountId) {
                    $0.hideWhen = true
                    $0.ghostMode = true
                }
            }
        })
        let second = settings.signal(accountPeerId: self.accountId).start(next: { values.append($0) })
        defer { first.dispose(); second.dispose() }
        settings.update(accountPeerId: self.accountId) {
            $0.hideOwnPremium = true
            $0.forceOffline = true
            $0.suppressReadReceipts = true
            $0.suppressTyping = true
            $0.suppressStoryReads = true
            $0.scheduleMessages = true
            $0.approximatePeerIds = [self.peerId]
        }
        XCTAssertEqual(values.count, 3)
        XCTAssertFalse(values[1].hideWhen)
        XCTAssertTrue(values[2].hideWhen)
        XCTAssertFalse(values[1].ghostMode)
        XCTAssertTrue(values[2].ghostMode)
        let expected = LocalPrivacyPreferences(hideOwnPremium: true, hideWhen: true, ghostMode: true, forceOffline: true, suppressReadReceipts: true, suppressTyping: true, suppressStoryReads: true, scheduleMessages: true, approximatePeerIds: [self.peerId])
        XCTAssertEqual(settings.current(accountPeerId: self.accountId), expected)
        XCTAssertEqual(settings.current(accountPeerId: self.otherAccountId), LocalPrivacyPreferences())
        XCTAssertEqual(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId), expected)
        settings.update(accountPeerId: self.accountId) { $0 = LocalPrivacyPreferences() }
        XCTAssertEqual(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId), LocalPrivacyPreferences())
    }

    func testConcurrentUpdatesDoNotLoseSelectedPeers() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = LocalPrivacySettings(defaults: defaults)
        DispatchQueue.concurrentPerform(iterations: 16) { index in
            let id = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(Int64(index + 1)))
            settings.update(accountPeerId: self.accountId) { $0.approximatePeerIds.insert(id) }
        }
        XCTAssertEqual(settings.current(accountPeerId: self.accountId).approximatePeerIds.count, 16)
        XCTAssertEqual(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId).approximatePeerIds.count, 16)
    }

    func testSharedStoreMigratesWithoutOverwritingAndInvalidatesCachedPolicyThroughNativeNotifications() throws {
        let suite = "LocalPrivacySharedTests.\(UUID().uuidString)"
        let legacySuite = suite + ".legacy"
        let sharedDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let legacy = try XCTUnwrap(UserDefaults(suiteName: legacySuite))
        defer {
            sharedDefaults.removePersistentDomain(forName: suite)
            legacy.removePersistentDomain(forName: legacySuite)
        }
        let accountKey = "localPrivacy.v1.\(self.accountId.toInt64())"
        legacy.set(["suppressProactiveOnlineStatus": true, "hideWhen": true], forKey: accountKey)
        legacy.set(true, forKey: "ghostMode")
        sharedDefaults.set(["forceOffline": true], forKey: "localPrivacy.v1.\(self.otherAccountId.toInt64())")
        legacy.set(["forceOffline": false], forKey: "localPrivacy.v1.\(self.otherAccountId.toInt64())")
        let writer = LocalPrivacySettings(defaults: legacy)
        writer.configureSharedDefaults(appGroupIdentifier: suite, migrateFrom: legacy)
        let reader = LocalPrivacySettings(defaults: legacy)
        reader.configureSharedDefaults(appGroupIdentifier: suite)
        XCTAssertEqual(reader.current(accountPeerId: self.accountId), LocalPrivacyPreferences(hideWhen: true, ghostMode: true))
        XCTAssertTrue(reader.current(accountPeerId: self.otherAccountId).forceOffline)

        let enabled = self.expectation(description: "native notification refreshes cached read protection")
        let disabled = self.expectation(description: "native notification restores cached read behavior")
        let sawEnabled = Atomic(value: false)
        let disposable = reader.signal(accountPeerId: self.accountId).start(next: { value in
            if value.suppressReadReceipts {
                let _ = sawEnabled.swap(true)
                enabled.fulfill()
            } else if sawEnabled.with({ $0 }) {
                disabled.fulfill()
            }
        })
        defer { disposable.dispose() }
        writer.update(accountPeerId: self.accountId) {
            $0.forceOffline = true
            $0.suppressReadReceipts = true
            $0.suppressTyping = true
            $0.suppressStoryReads = true
            $0.scheduleMessages = true
        }
        self.wait(for: [enabled], timeout: 2)
        XCTAssertEqual(reader.current(accountPeerId: self.accountId), writer.current(accountPeerId: self.accountId))
        writer.update(accountPeerId: self.accountId) { $0.suppressReadReceipts = false }
        self.wait(for: [disabled], timeout: 2)
        XCTAssertFalse(reader.current(accountPeerId: self.accountId).suppressReadReceipts)
        XCTAssertTrue(reader.current(accountPeerId: self.accountId).suppressTyping)
        XCTAssertFalse(reader.current(accountPeerId: self.otherAccountId).suppressTyping)

        let relaunched = LocalPrivacySettings(defaults: legacy)
        relaunched.configureSharedDefaults(appGroupIdentifier: suite, migrateFrom: legacy)
        XCTAssertEqual(relaunched.current(accountPeerId: self.accountId), writer.current(accountPeerId: self.accountId), "stale pre-migration values must not replace shared policy")
    }

    func testDamagedDefaultsIgnoreInvalidIdentifiersAndKeepSafeDefaults() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([
            "hideOwnPremium": "invalid",
            "suppressProactiveOnlineStatus": "invalid",
            "forceOffline": "invalid",
            "suppressReadReceipts": "invalid",
            "suppressTyping": "invalid",
            "suppressStoryReads": "invalid",
            "scheduleMessages": "invalid",
            "approximatePeerIds": ["invalid", "-1", String(Int64.max), String(self.peerId.toInt64())]
        ] as [String: Any], forKey: "localPrivacy.v1.\(self.accountId.toInt64())")
        XCTAssertEqual(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId), LocalPrivacyPreferences(approximatePeerIds: [self.peerId]))
    }

    func testOlderPreferencesKeepValuesWithoutEnablingLegacyGhostMode() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "ghostMode")
        defaults.set([
            "hideOwnPremium": true,
            "hideWhen": true,
            "ghostMode": true,
            "approximatePeerIds": [String(self.peerId.toInt64())]
        ] as [String: Any], forKey: "localPrivacy.v1.\(self.accountId.toInt64())")
        let settings = LocalPrivacySettings(defaults: defaults)
        XCTAssertEqual(settings.current(accountPeerId: self.accountId), LocalPrivacyPreferences(hideOwnPremium: true, hideWhen: true, approximatePeerIds: [self.peerId]))
        settings.update(accountPeerId: self.accountId) { $0.ghostMode = true }
        XCTAssertTrue(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId).ghostMode)
        XCTAssertFalse(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.otherAccountId).ghostMode)
    }

    func testScopedModelsPreserveRawEncodingAndAreImmediatelyReversible() throws {
        let settings = LocalPrivacySettings.shared
        let previous = settings.current(accountPeerId: self.accountId)
        let otherPrevious = settings.current(accountPeerId: self.otherAccountId)
        defer {
            settings.update(accountPeerId: self.accountId) { $0 = previous }
            settings.update(accountPeerId: self.otherAccountId) { $0 = otherPrevious }
        }
        settings.update(accountPeerId: self.accountId) {
            $0 = LocalPrivacyPreferences(hideOwnPremium: true, approximatePeerIds: [self.peerId])
        }
        settings.update(accountPeerId: self.otherAccountId) { $0 = LocalPrivacyPreferences(hideOwnPremium: true) }
        let _ = settings.updatePresencePrivacy(accountPeerId: self.otherAccountId, accountIsPremium: true, sharesPresence: [self.peerId: true])

        let user = self.user(id: self.accountId, flags: [.isPremium])
        let own = try XCTUnwrap(user.withLocalPresentationContext(accountPeerId: self.accountId, peerId: user.id) as? TelegramUser)
        XCTAssertFalse(own.isPremium)
        XCTAssertTrue(own.isPremiumForServer)
        XCTAssertEqual(self.encoded(user), self.encoded(own))
        XCTAssertTrue((own.withLocalPresentationContext(accountPeerId: self.accountId, peerId: user.id) as? TelegramUser) === own)
        let seenFromOtherAccount = try XCTUnwrap(own.withLocalPresentationContext(accountPeerId: self.otherAccountId, peerId: user.id) as? TelegramUser)
        XCTAssertTrue(seenFromOtherAccount.isPremium)

        let raw = TelegramUserPresence(status: .present(until: Int32.max), lastActivity: 2000000000)
        let scoped = try XCTUnwrap(raw.withLocalPresentationContext(accountPeerId: self.accountId, peerId: self.peerId) as? TelegramUserPresence)
        let otherScoped = try XCTUnwrap(scoped.withLocalPresentationContext(accountPeerId: self.otherAccountId, peerId: self.peerId) as? TelegramUserPresence)
        XCTAssertEqual(EnginePeer.Presence(scoped), EnginePeer.Presence(status: .recently(isHidden: false), lastActivity: raw.lastActivity))
        XCTAssertEqual(EnginePeer.Presence(otherScoped), EnginePeer.Presence(raw))
        XCTAssertEqual(self.encoded(raw), self.encoded(scoped))
        settings.update(accountPeerId: self.accountId) { $0 = LocalPrivacyPreferences() }
        XCTAssertTrue(own.isPremium)
        XCTAssertEqual(EnginePeer.Presence(scoped), EnginePeer.Presence(raw))
    }

    func testHidingProfileBalancesOnlyAffectsOtherPeopleOnThisAccount() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = LocalPrivacySettings(defaults: defaults)
        settings.update(accountPeerId: self.accountId) { $0.hideProfileBalance = true }
        let reopened = LocalPrivacySettings(defaults: defaults)
        let hidden = reopened.current(accountPeerId: self.accountId)
        XCTAssertTrue(hidden.shouldHideProfileBalance(accountPeerId: self.accountId, peerId: self.peerId))
        XCTAssertFalse(hidden.shouldHideProfileBalance(accountPeerId: self.accountId, peerId: self.accountId))
        XCTAssertFalse(hidden.hideProfileLevel)
        XCTAssertFalse(reopened.current(accountPeerId: self.otherAccountId).hideProfileBalance)
        reopened.update(accountPeerId: self.accountId) { $0.hideProfileBalance = false }
        XCTAssertFalse(reopened.current(accountPeerId: self.accountId).shouldHideProfileBalance(accountPeerId: self.accountId, peerId: self.peerId))
    }

    func testPausingApproximationKeepsTheOldListAndIndependentPrivacyRules() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["approximatePeerIds": [String(self.peerId.toInt64())]], forKey: "localPrivacy.v1.\(self.accountId.toInt64())")
        let settings = LocalPrivacySettings(defaults: defaults)
        let presence = TelegramUserPresence(status: .present(until: 1900000000), lastActivity: 0)
        func status(_ settings: LocalPrivacySettings) -> UserPresenceStatus {
            settings.presentation(presence, accountPeerId: self.accountId, peerId: self.peerId, timestamp: 1900000100).status
        }
        XCTAssertEqual(status(settings), .recently(isHidden: false))
        settings.update(accountPeerId: self.accountId) {
            $0.approximateLastSeenEnabled = false
            $0.hideStories = true
            $0.hideProfileLevel = true
            $0.localPremium = true
        }
        let reopened = LocalPrivacySettings(defaults: defaults)
        let preferences = reopened.current(accountPeerId: self.accountId)
        XCTAssertEqual(preferences.approximatePeerIds, [self.peerId])
        XCTAssertTrue(preferences.hideStories && preferences.hideProfileLevel && preferences.localPremium)
        XCTAssertFalse(preferences.suppressStoryReads)
        XCTAssertEqual(reopened.current(accountPeerId: self.otherAccountId), LocalPrivacyPreferences())
        XCTAssertEqual(status(reopened), presence.status)
        reopened.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        XCTAssertEqual(status(reopened), .recently(isHidden: true))
        reopened.update(accountPeerId: self.accountId) { $0.hideWhen = true }
        XCTAssertEqual(status(reopened), .recently(isHidden: false))
        reopened.update(accountPeerId: self.accountId) { $0.hideOwnPremium = false }
        XCTAssertEqual(status(reopened), presence.status)
        reopened.update(accountPeerId: self.accountId) { $0.approximateLastSeenEnabled = true }
        XCTAssertEqual(status(reopened), .recently(isHidden: false))
    }

    func testChatListMessagingPermissionUsesActualPremiumInBothPresentationModes() throws {
        let settings = LocalPrivacySettings.shared
        let previous = settings.current(accountPeerId: self.accountId)
        defer { settings.update(accountPeerId: self.accountId) { $0 = previous } }
        let target = self.user(id: self.peerId, flags: [.requirePremium])
        let entry = ChatListEntry.MessageEntry(ChatListEntry.MessageEntryData(
            index: ChatListIndex(pinningIndex: nil, messageIndex: MessageIndex(id: MessageId(peerId: target.id, namespace: Namespaces.Message.Cloud, id: 1), timestamp: 1)),
            messages: [], readState: nil, isRemovedFromTotalUnreadCount: false,
            embeddedInterfaceState: nil, renderedPeer: RenderedPeer(peer: target), presence: nil,
            summaryInfo: [:], forumTopicData: nil, topForumTopics: [], hasFailed: false,
            isContact: false, autoremoveTimeout: nil, storyStats: nil,
            extractedCachedData: ExtractedChatListItemCachedData(isPremiumRequiredToMessage: true)
        ))

        for actualPremium in [true, false] {
            let raw = self.user(id: self.accountId, flags: actualPremium ? [.isPremium] : [])
            let account = try XCTUnwrap(raw.withLocalPresentationContext(accountPeerId: self.accountId, peerId: self.accountId) as? TelegramUser)
            for showPremium in [false, true, false] {
                settings.update(accountPeerId: self.accountId) {
                    if showPremium { $0.localPremium = true } else { $0.hideOwnPremium = true }
                }
                XCTAssertEqual(EnginePeer(account).isPremium, showPremium)
                XCTAssertEqual(EnginePeer(account).isPremiumForServer, actualPremium)
                XCTAssertEqual(settings.current(accountPeerId: self.accountId).hideOwnPremium, !showPremium)
                XCTAssertEqual(settings.current(accountPeerId: self.accountId).localPremium, showPremium)
                XCTAssertEqual(self.encoded(account), self.encoded(raw))
                XCTAssertFalse(target.isPremium)
                let item = try XCTUnwrap(EngineChatList.Item(entry, accountPeerId: self.accountId, accountPeer: account, displayAsTopicList: false))
                XCTAssertEqual(item.isPremiumRequiredToMessage, !actualPremium)
            }
            settings.update(accountPeerId: self.accountId) { $0.hideOwnPremium = false }
            XCTAssertEqual(account.isPremium, actualPremium)
        }
    }

    func testObservedActivityWindowExpiryRenewalAndInvalidTimestamps() {
        let now: Int32 = 1700000000
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: now, relativeTo: now), now + 30)
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: now, relativeTo: now + 30), now + 30)
        XCTAssertNil(userPresenceActivityUntil(lastActivity: now, relativeTo: now + 31))
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: now + 20, relativeTo: now + 31), now + 50)
        XCTAssertNil(userPresenceActivityUntil(lastActivity: 0, relativeTo: 0))
        XCTAssertNil(userPresenceActivityUntil(lastActivity: now + 1, relativeTo: now))
        XCTAssertNil(userPresenceActivityUntil(lastActivity: Int32.max, relativeTo: now))
        XCTAssertNil(userPresenceActivityUntil(lastActivity: Int32.min, relativeTo: now))
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: Int32.max - 1, relativeTo: Int32.max), Int32.max)

        let preferences = LocalPrivacyPreferences(approximatePeerIds: [self.peerId])
        for status: UserPresenceStatus in [.present(until: now - 10000), .recently(isHidden: true), .lastWeek(isHidden: true), .lastMonth(isHidden: true), .none] {
            let raw = TelegramUserPresence(status: status, lastActivity: now)
            for timestamp in [now, now + 30, now + 31] {
                let output = localPrivacyPresence(raw, preferences: preferences, peerId: self.peerId, timestamp: timestamp)
                XCTAssertEqual(output.status, .recently(isHidden: false))
                XCTAssertEqual(output.lastActivity, now)
            }
            XCTAssertEqual(raw.status, status)
        }
        let polled = TelegramUserPresence(status: .present(until: Int32.max), lastActivity: 0)
        let output = localPrivacyPresence(polled, preferences: preferences, peerId: self.peerId, timestamp: now)
        XCTAssertEqual(output.status, .recently(isHidden: false))
        XCTAssertNil(userPresenceActivityUntil(lastActivity: output.lastActivity, relativeTo: now))
        XCTAssertEqual(localPrivacyPresence(polled, preferences: LocalPrivacyPreferences(), peerId: self.peerId, timestamp: now).status, polled.status)
    }

    func testRealPrivacyContactsExceptionsMembershipAndTargetSubscription() {
        let id = self.peerId.id._internalGetInt64Value()
        func target(contact: Bool = false, closeFriend: Bool = false, premium: Bool = false, bot: Bool = false) -> LocalPresencePrivacyTarget {
            return LocalPresencePrivacyTarget(id: self.peerId, isContact: contact, isCloseFriend: closeFriend, isPremium: premium, isBot: bot)
        }
        func allows(_ rules: [LocalPresencePrivacyRule]?, _ target: LocalPresencePrivacyTarget, _ membership: [Int64: Bool] = [:]) -> Bool? {
            return localPresencePrivacyAllows(rules, target: target, membership: { membership[$0] })
        }
        XCTAssertNil(allows(nil, target()))
        XCTAssertEqual(allows([.allowAll], target()), true)
        XCTAssertEqual(allows([.contacts(true)], target()), false)
        XCTAssertEqual(allows([.contacts(true)], target(contact: true)), true)
        XCTAssertEqual(allows([.users(false, [id]), .allowAll], target(contact: true)), false)
        XCTAssertEqual(allows([.users(true, [id]), .denyAll], target()), true)
        XCTAssertEqual(allows([.contacts(false), .allowAll], target(contact: true)), false)
        XCTAssertEqual(allows([.contacts(false), .allowAll], target()), true)
        XCTAssertNil(allows([.chatParticipants(false, [7]), .allowAll], target()))
        XCTAssertEqual(allows([.chatParticipants(false, [7]), .allowAll], target(), [7: true]), false)
        XCTAssertEqual(allows([.chatParticipants(false, [7]), .allowAll], target(), [7: false]), true)
        XCTAssertEqual(allows([.chatParticipants(true, [7]), .denyAll], target(), [7: true]), true)
        XCTAssertEqual(allows([.chatParticipants(true, [7]), .denyAll], target(), [7: false]), false)
        XCTAssertEqual(allows([.users(true, [id]), .chatParticipants(false, [7]), .allowAll], target(), [7: true]), true)
        XCTAssertEqual(allows([.premium, .denyAll], target(premium: true)), true)
        XCTAssertEqual(allows([.premium, .denyAll], target()), false)
        XCTAssertEqual(allows([.closeFriends, .denyAll], target(contact: true, closeFriend: true)), true)
        XCTAssertEqual(allows([.closeFriends, .denyAll], target(closeFriend: true)), false)
        XCTAssertEqual(allows([.bots(true), .denyAll], target(bot: true)), true)
        XCTAssertEqual(allows([.bots(false), .allowAll], target(bot: true)), false)
    }

    func testReciprocityIsAccountScopedReversibleAndIndependentOfHideWhen() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = LocalPrivacySettings(defaults: defaults)
        let now: Int32 = 1700000000
        let raw = TelegramUserPresence(status: .present(until: now + 100), lastActivity: now)
        let bytes = self.encoded(raw)
        settings.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).status, .recently(isHidden: true))
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.otherAccountId, peerId: self.peerId, timestamp: now).status, raw.status)
        let _ = settings.updatePresencePrivacy(accountPeerId: self.accountId, accountIsPremium: true, sharesPresence: [self.peerId: true])
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).status, raw.status)
        settings.update(accountPeerId: self.otherAccountId) { $0.hideOwnPremium = true }
        let _ = settings.updatePresencePrivacy(accountPeerId: self.otherAccountId, accountIsPremium: true, sharesPresence: [self.peerId: false])
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.otherAccountId, peerId: self.peerId, timestamp: now).status, .recently(isHidden: true))
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).status, raw.status)
        let _ = settings.updatePresencePrivacy(accountPeerId: self.accountId, accountIsPremium: true, sharesPresence: [self.peerId: false])
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).lastActivity, now)
        settings.update(accountPeerId: self.accountId) { $0.hideWhen = true }
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).status, .recently(isHidden: false))
        settings.update(accountPeerId: self.accountId) { $0.hideOwnPremium = false }
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).status, raw.status)
        settings.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        let _ = settings.updatePresencePrivacy(accountPeerId: self.accountId, accountIsPremium: false, sharesPresence: [:])
        XCTAssertEqual(settings.presentation(raw, accountPeerId: self.accountId, peerId: self.peerId, timestamp: now).status, raw.status)
        XCTAssertEqual(self.encoded(raw), bytes)
    }
}
