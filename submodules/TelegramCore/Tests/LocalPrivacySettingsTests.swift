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

    private func user(id: PeerId, flags: TelegramUserFlags) -> TelegramUser {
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
            let raw = TelegramUserPresence(status: .present(until: until), lastActivity: now)
            let output = localPrivacyPresence(raw, preferences: preferences, peerId: self.peerId, timestamp: now)
            XCTAssertEqual(output.status, expected, "until=\(until)")
            XCTAssertEqual(output.lastActivity, 0)
            XCTAssertEqual(raw.status, .present(until: until))
            XCTAssertEqual(raw.lastActivity, now)
        }
    }

    func testApproximateServerBinsArePreservedWithoutOnlineActivityOrPrompt() {
        let cases: [(UserPresenceStatus, UserPresenceStatus)] = [
            (.recently(isHidden: true), .recently(isHidden: false)),
            (.lastWeek(isHidden: true), .lastWeek(isHidden: false)),
            (.lastMonth(isHidden: true), .lastMonth(isHidden: false)),
            (.none, .none)
        ]
        for (input, expected) in cases {
            let raw = TelegramUserPresence(status: input, lastActivity: 2000000000)
            let output = localPrivacyPresence(raw, preferences: LocalPrivacyPreferences(approximatePeerIds: [self.peerId]), peerId: self.peerId, timestamp: 2000000000)
            XCTAssertEqual(output.status, expected)
            XCTAssertEqual(output.lastActivity, 0)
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
                settings.update(accountPeerId: self.accountId) { $0.hideWhen = true }
            }
        })
        let second = settings.signal(accountPeerId: self.accountId).start(next: { values.append($0) })
        defer { first.dispose(); second.dispose() }
        settings.update(accountPeerId: self.accountId) {
            $0.hideOwnPremium = true
            $0.approximatePeerIds = [self.peerId]
        }
        XCTAssertEqual(values.count, 3)
        XCTAssertFalse(values[1].hideWhen)
        XCTAssertTrue(values[2].hideWhen)
        XCTAssertEqual(settings.current(accountPeerId: self.otherAccountId), LocalPrivacyPreferences())
        XCTAssertEqual(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId), settings.current(accountPeerId: self.accountId))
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

    func testDamagedDefaultsIgnoreInvalidIdentifiersAndKeepSafeDefaults() throws {
        let suite = "LocalPrivacySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([
            "hideOwnPremium": "invalid",
            "approximatePeerIds": ["invalid", "-1", String(Int64.max), String(self.peerId.toInt64())]
        ] as [String: Any], forKey: "localPrivacy.v1.\(self.accountId.toInt64())")
        XCTAssertEqual(LocalPrivacySettings(defaults: defaults).current(accountPeerId: self.accountId), LocalPrivacyPreferences(approximatePeerIds: [self.peerId]))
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
        XCTAssertEqual(EnginePeer.Presence(scoped), EnginePeer.Presence(status: .recently(isHidden: false), lastActivity: 0))
        XCTAssertEqual(EnginePeer.Presence(otherScoped), EnginePeer.Presence(raw))
        XCTAssertEqual(self.encoded(raw), self.encoded(scoped))
        settings.update(accountPeerId: self.accountId) { $0 = LocalPrivacyPreferences() }
        XCTAssertTrue(own.isPremium)
        XCTAssertEqual(EnginePeer.Presence(scoped), EnginePeer.Presence(raw))
    }

    func testChatListMessagingPermissionUsesActualPremiumWhileLocallyHidden() throws {
        let settings = LocalPrivacySettings.shared
        let previous = settings.current(accountPeerId: self.accountId)
        defer { settings.update(accountPeerId: self.accountId) { $0 = previous } }
        settings.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }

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
            XCTAssertFalse(account.isPremium)
            let item = try XCTUnwrap(EngineChatList.Item(entry, accountPeerId: self.accountId, accountPeer: account, displayAsTopicList: false))
            XCTAssertEqual(item.isPremiumRequiredToMessage, !actualPremium)
        }
    }
}
