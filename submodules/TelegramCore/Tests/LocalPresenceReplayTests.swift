import Foundation
import XCTest
import Postbox
import SwiftSignalKit
import TelegramApi
@testable import TelegramCore
@testable import TemporaryCachedPeerDataManager

/// The production interpreter/replayer, a real on-disk Postbox and the existing scripted
/// Network fixture. These tests do not substitute a presence store or a privacy RPC.
final class LocalPresenceReplayTests: XCTestCase {
    private var fixture: StateSyncFixture!
    private var server: ScriptedServer?
    private var network: Network?
    private var service: Disposable?
    private let accountId = StateSyncFixture.accountPeerId
    private let peerId = StateSyncFixture.userPeerId(2000)
    private let date: Int32 = 1700000000
    private var previousPreferences: LocalPrivacyPreferences!

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.previousPreferences = LocalPrivacySettings.shared.current(accountPeerId: self.accountId)
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0 = LocalPrivacyPreferences() }
        let _ = LocalPrivacySettings.shared.updatePresencePrivacy(accountPeerId: self.accountId, accountIsPremium: nil, sharesPresence: [:])
        self.fixture = try StateSyncFixture(name: "local-presence")
        self.fixture.seedAccount(state: AuthorizedAccountState.State(pts: 100, qts: 5, date: self.date, seq: 10))
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: self.peerId, accessHash: 1, firstName: "Peer")])
        self.fixture.seedChat(peerId: self.peerId)
        self.fixture.transaction { transaction in
            transaction.setLocalPresentationAccountPeerId(self.accountId)
        }
    }

    override func tearDown() {
        self.service?.dispose()
        self.service = nil
        self.server?.dropHeld()
        self.network = nil
        self.server = nil
        if let fixture = self.fixture { XCTAssertTrue(fixture.close(), "presence service retained Postbox after disposal") }
        self.fixture = nil
        if let previousPreferences = self.previousPreferences {
            LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0 = previousPreferences }
        }
        let _ = LocalPrivacySettings.shared.updatePresencePrivacy(accountPeerId: self.accountId, accountIsPremium: nil, sharesPresence: [:])
        super.tearDown()
    }

    private func seedPresence(_ status: UserPresenceStatus, activity: Int32 = 0) {
        self.fixture.transaction { transaction in
            transaction.updatePeerPresencesInternal(presences: [self.peerId: TelegramUserPresence(status: status, lastActivity: activity)], merge: { _, updated in updated })
        }
    }

    private func presence() -> TelegramUserPresence? {
        return self.fixture.transaction { $0.getPeerPresence(peerId: self.peerId) as? TelegramUserPresence } ?? nil
    }

    private func replay(_ operations: [AccountStateMutationOperation] = [], updates: [Api.Update] = [], date: Int32? = nil, serverTime: Int32? = nil) {
        let replayed = self.fixture.transaction { transaction -> Bool in
            guard let snapshot = (transaction.getState() as? AuthorizedAccountState)?.state else { return false }
            let peers = [self.accountId, self.peerId].reduce(into: [PeerId: Peer]()) { result, id in result[id] = transaction.getPeer(id) }
            let initial = AccountInitialState(state: snapshot, peerIds: Set(peers.keys), peerIdsRequiringLocalChatState: [], channelStates: [:], peerChatInfos: [:], locallyGeneratedMessageTimestamps: [:], channelsToPollExplicitely: [])
            var state = AccountMutableState(initialState: initial, initialPeers: peers, initialReferencedReplyMessageIds: ReferencedReplyMessageIds(), initialReferencedGeneralMessageIds: [], initialStoredMessages: [], initialStoredStories: [:], initialReadInboxMaxIds: [:], storedMessagesByPeerIdAndTimestamp: [:], initialSentScheduledMessageIds: [])
            for operation in operations { state.addOperation(operation) }
            var interpreter = UpdateInterpreter(accountPeerId: self.accountId, state: state, updatesDate: date, serverTime: serverTime ?? self.date)
            for update in updates { interpreter.apply(update) }
            let final = AccountFinalState(state: interpreter.updatedState, shouldPoll: false, incomplete: false, discard: false)
            let replayer = FinalStateReplayer(accountManager: self.fixture.accountManager, postbox: self.fixture.postbox, accountPeerId: self.accountId, encryptionProvider: UnusedEncryptionProvider(), auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), messagesRemovedContext: MessagesRemovedContext())
            return replayer.applyReplay(final, policy: .verified, removePossiblyDeliveredMessagesUniqueIds: [:], transaction: transaction) != nil
        }
        XCTAssertEqual(replayed, true)
    }

    private func message(_ id: Int32, timestamp: Int32, incoming: Bool = true, automatic: Bool = false) -> StoreMessage {
        let attributes: [MessageAttribute] = automatic ? [NotificationInfoMessageAttribute(flags: [.automaticMessage])] : []
        return StoreMessage(id: MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: timestamp, flags: incoming ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: incoming ? self.peerId : self.accountId, text: "message", attributes: attributes, media: [])
    }

    func testIncomingMessageAndDatedPrivateReadRenewActivityOnRawExactPresence() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.approximatePeerIds = [self.peerId] }
        self.seedPresence(.present(until: self.date - 1000))
        self.replay([.AddMessages([self.message(1, timestamp: self.date)], .UpperHistoryBlock)])
        let received = try XCTUnwrap(self.presence())
        XCTAssertEqual(received.lastActivity, self.date)
        XCTAssertEqual(received.status, .present(until: self.date))
        XCTAssertEqual(received.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: false))
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: received.localPrivacyPresentation(relativeTo: self.date).lastActivity, relativeTo: self.date), self.date + 30)
        XCTAssertNil(userPresenceActivityUntil(lastActivity: received.localPrivacyPresentation(relativeTo: self.date + 31).lastActivity, relativeTo: self.date + 31))
        XCTAssertEqual(received.localPrivacyPresentation(relativeTo: self.date + 31).status, .recently(isHidden: false))

        let read = Api.Update.updateReadHistoryOutbox(.init(peer: .peerUser(.init(userId: self.peerId.id._internalGetInt64Value())), maxId: 1, pts: 101, ptsCount: 1))
        self.replay(updates: [read], date: self.date + 20)
        let renewed = try XCTUnwrap(self.presence())
        XCTAssertEqual(renewed.lastActivity, self.date + 20)
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: renewed.lastActivity, relativeTo: self.date + 31), self.date + 50)
        self.replay([.ReadOutbox(MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 1), self.date + 10)])
        XCTAssertEqual(self.presence()?.lastActivity, self.date + 20)
        self.replay([.UpdatePeerActivity(self.peerId, Int32.max)])
        XCTAssertEqual(self.presence()?.lastActivity, self.date + 20)
        XCTAssertNil(userPresenceActivityUntil(lastActivity: self.presence()?.lastActivity ?? 0, relativeTo: self.date + 51))

        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.approximatePeerIds = [] }
        XCTAssertEqual(renewed.localPrivacyPresentation(relativeTo: self.date + 31).status, renewed.status)
    }

    func testFutureMessageCannotEclipseValidActivityAndReciprocalOnlyNoneBecomesRecently() throws {
        self.makeAccountPremium()
        self.seedPresence(.none)
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [.privacyValueDisallowAll])
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.replay([.AddMessages([self.message(1, timestamp: self.date), self.message(2, timestamp: Int32.max)], .UpperHistoryBlock)])
        let presence = try XCTUnwrap(self.presence())
        XCTAssertEqual(presence.status, .none)
        XCTAssertEqual(presence.lastActivity, self.date)
        XCTAssertEqual(presence.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: true))
        XCTAssertEqual(userPresenceActivityUntil(lastActivity: presence.localPrivacyPresentation(relativeTo: self.date).lastActivity, relativeTo: self.date), self.date + 30)
        XCTAssertEqual(presence.localPrivacyPresentation(relativeTo: self.date + 31).status, .recently(isHidden: true))
        XCTAssertNil(userPresenceActivityUntil(lastActivity: presence.lastActivity, relativeTo: self.date + 31))
    }

    func testProfileReadsStatusPollingHistoryAndAutomaticMessagesAreNotActivity() throws {
        self.seedPresence(.present(until: self.date - 1000))
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.approximatePeerIds = [self.peerId] }
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date + 20)
        self.fixture.transaction { transaction in
            updatePeerPresencesClean(transaction: transaction, accountPeerId: self.accountId, peerPresences: [self.peerId: UpdatedApiPresence(status: .userStatusOnline(.init(expires: Int32.max)), isMin: false)])
        }
        self.replay([
            .AddMessages([self.message(1, timestamp: self.date)], .Random),
            .AddMessages([self.message(2, timestamp: self.date, incoming: false), self.message(3, timestamp: self.date, automatic: true)], .UpperHistoryBlock),
            .ReadOutbox(MessageId(peerId: StateSyncFixture.channelPeerId(7), namespace: Namespaces.Message.Cloud, id: 1), self.date),
            .ReadOutbox(MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 1), nil)
        ])
        let polled = try XCTUnwrap(self.presence())
        XCTAssertEqual(polled.status, .present(until: Int32.max))
        XCTAssertEqual(polled.lastActivity, 0)
        XCTAssertEqual(polled.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: false))
        XCTAssertNil(userPresenceActivityUntil(lastActivity: polled.localPrivacyPresentation(relativeTo: self.date).lastActivity, relativeTo: self.date))
    }

    func testDatedTypingIsActivityButCancelAndStaleTypingAreNot() {
        self.seedPresence(.recently(isHidden: false))
        let typing = Api.Update.updateUserTyping(.init(flags: 0, userId: self.peerId.id._internalGetInt64Value(), topMsgId: nil, action: .sendMessageTypingAction))
        self.replay(updates: [typing], date: self.date, serverTime: self.date)
        XCTAssertEqual(self.presence()?.lastActivity, self.date)
        let cancel = Api.Update.updateUserTyping(.init(flags: 0, userId: self.peerId.id._internalGetInt64Value(), topMsgId: nil, action: .sendMessageCancelAction))
        self.replay(updates: [cancel], date: self.date + 20, serverTime: self.date + 20)
        self.replay(updates: [typing], date: self.date + 10, serverTime: self.date + 100)
        self.replay(updates: [typing], date: nil, serverTime: self.date + 100)
        self.replay(updates: [typing], date: Int32.max, serverTime: self.date + 100)
        XCTAssertEqual(self.presence()?.lastActivity, self.date)
    }

    func testOpenMemberListReceivesDatedActivityExpiryAndNextActivityWithoutReloadingMembership() throws {
        for selected in [false, true] {
            LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.approximatePeerIds = selected ? [self.peerId] : [] }
            self.seedPresence(selected ? .present(until: Int32.max) : .recently(isHidden: false))
            let cached = RenderedChannelParticipant(
                participant: .member(id: self.peerId, invitedAt: 0, adminInfo: nil, banInfo: nil, rank: nil, subscriptionUntilDate: nil),
                peer: EnginePeer(StateSyncFixture.makeUser(id: self.peerId, accessHash: 1, firstName: "Peer")),
                presences: [self.peerId: try XCTUnwrap(self.presence())]
            )
            let recorder = SignalRecorder<ChannelMemberListState>()
            let disposable = channelMemberListStateWithPeerUpdates(postbox: self.fixture.postbox, state: ChannelMemberListState(list: [cached], peerStoryStats: [:], loadingState: .ready(hasMore: false))).start(next: recorder.record)
            defer { disposable.dispose() }
            recorder.wait(timeout: 2.0) { !$0.isEmpty }
            let initial = try XCTUnwrap(recorder.values.last?.list.first)
            let initialPresence = try XCTUnwrap(initial.presences[self.peerId] as? TelegramUserPresence)
            XCTAssertNil(userPresenceActivityUntil(lastActivity: initialPresence.localPrivacyPresentation(relativeTo: self.date).lastActivity, relativeTo: self.date), "a cached server expiry must not open an activity window")

            let typing = Api.Update.updateUserTyping(.init(flags: 0, userId: self.peerId.id._internalGetInt64Value(), topMsgId: nil, action: .sendMessageTypingAction))
            self.replay(updates: [typing], date: self.date, serverTime: self.date)
            recorder.wait(timeout: 2.0) { ($0.last?.list.first?.presences[self.peerId] as? TelegramUserPresence)?.lastActivity == self.date }
            let active = try XCTUnwrap(recorder.values.last?.list.first)
            let activePresence = try XCTUnwrap(active.presences[self.peerId] as? TelegramUserPresence)
            XCTAssertNotEqual(initial, active, "the real member-list diff must not discard activity-only updates")
            XCTAssertEqual(activePresence.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: false))
            XCTAssertEqual(userPresenceActivityUntil(lastActivity: activePresence.lastActivity, relativeTo: self.date + 30), self.date + 30)
            XCTAssertNil(userPresenceActivityUntil(lastActivity: activePresence.lastActivity, relativeTo: self.date + 31))
            XCTAssertEqual(activePresence.localPrivacyPresentation(relativeTo: self.date + 31).status, .recently(isHidden: false))

            self.replay(updates: [typing], date: self.date + 40, serverTime: self.date + 40)
            recorder.wait(timeout: 2.0) { ($0.last?.list.first?.presences[self.peerId] as? TelegramUserPresence)?.lastActivity == self.date + 40 }
            let renewed = try XCTUnwrap(recorder.values.last?.list.first)
            let renewedPresence = try XCTUnwrap(renewed.presences[self.peerId] as? TelegramUserPresence)
            XCTAssertNotEqual(active, renewed)
            XCTAssertEqual(userPresenceActivityUntil(lastActivity: renewedPresence.lastActivity, relativeTo: self.date + 40), self.date + 70)
            XCTAssertEqual(renewed.participant, cached.participant)
            XCTAssertEqual(renewedPresence.status, selected ? .present(until: Int32.max) : .recently(isHidden: false))
        }
    }

    func testMemberListDoesNotReviveActivityFromACachedSnapshotMissingFromItsAccount() throws {
        let cached = RenderedChannelParticipant(
            participant: .member(id: self.peerId, invitedAt: 0, adminInfo: nil, banInfo: nil, rank: nil, subscriptionUntilDate: nil),
            peer: EnginePeer(StateSyncFixture.makeUser(id: self.peerId, accessHash: 1, firstName: "Peer")),
            presences: [self.peerId: TelegramUserPresence(status: .recently(isHidden: false), lastActivity: self.date)]
        )
        let recorder = SignalRecorder<ChannelMemberListState>()
        let disposable = channelMemberListStateWithPeerUpdates(postbox: self.fixture.postbox, state: ChannelMemberListState(list: [cached], peerStoryStats: [:], loadingState: .ready(hasMore: false))).start(next: recorder.record)
        defer { disposable.dispose() }
        recorder.wait(timeout: 2.0) { !$0.isEmpty }
        let current = try XCTUnwrap(recorder.values.last?.list.first)
        XCTAssertNil(current.presences[self.peerId])
        XCTAssertNotEqual(cached, current)
        XCTAssertNil(self.presence(), "presentation must not write the cached snapshot into Postbox")
    }

    func testMemberRowDiffIncludesOwnActivityButNotAnAssociatedUsersActivity() {
        let associatedId = StateSyncFixture.userPeerId(2001)
        let member = ChannelParticipant.member(id: self.peerId, invitedAt: 0, adminInfo: nil, banInfo: nil, rank: nil, subscriptionUntilDate: nil)
        let peer = EnginePeer(StateSyncFixture.makeUser(id: self.peerId, accessHash: 1, firstName: "Peer"))
        let own = TelegramUserPresence(status: .recently(isHidden: false), lastActivity: 0)
        let initial = RenderedChannelParticipant(participant: member, peer: peer, presences: [self.peerId: own, associatedId: TelegramUserPresence(status: .recently(isHidden: false), lastActivity: 0)])
        let associatedUpdate = RenderedChannelParticipant(participant: member, peer: peer, presences: [self.peerId: own, associatedId: TelegramUserPresence(status: .recently(isHidden: false), lastActivity: self.date)])
        XCTAssertEqual(initial, associatedUpdate)
        let ownUpdate = RenderedChannelParticipant(participant: member, peer: peer, presences: [self.peerId: TelegramUserPresence(status: own.status, lastActivity: self.date)])
        XCTAssertNotEqual(initial, ownUpdate)
        XCTAssertNotEqual(initial, RenderedChannelParticipant(participant: member, peer: peer))
    }

    func testMemberListUsesItsAccountPostboxAndKeepsLocalPolicyRevisionsInDiffs() throws {
        let settings = LocalPrivacySettings.shared
        let otherAccount = StateSyncFixture.userPeerId(991000301)
        let previousOther = settings.current(accountPeerId: otherAccount)
        let otherFixture = try StateSyncFixture(name: "member-presence-other-account")
        defer {
            XCTAssertTrue(otherFixture.close())
            settings.update(accountPeerId: otherAccount) { $0 = previousOther }
        }
        settings.update(accountPeerId: self.accountId) { $0.approximatePeerIds = [self.peerId] }
        settings.update(accountPeerId: otherAccount) { $0 = LocalPrivacyPreferences() }
        self.seedPresence(.present(until: Int32.max))
        otherFixture.seedPeers([StateSyncFixture.makeUser(id: self.peerId, accessHash: 1, firstName: "Peer")])
        otherFixture.transaction { transaction in
            transaction.setLocalPresentationAccountPeerId(otherAccount)
            transaction.updatePeerPresencesInternal(presences: [self.peerId: TelegramUserPresence(status: .present(until: Int32.max), lastActivity: 0)], merge: { _, updated in updated })
        }
        let cached = RenderedChannelParticipant(
            participant: .member(id: self.peerId, invitedAt: 0, adminInfo: nil, banInfo: nil, rank: nil, subscriptionUntilDate: nil),
            peer: EnginePeer(StateSyncFixture.makeUser(id: self.peerId, accessHash: 1, firstName: "Peer")),
            presences: [self.peerId: try XCTUnwrap(self.presence())]
        )
        let state = ChannelMemberListState(list: [cached], peerStoryStats: [:], loadingState: .ready(hasMore: false))
        let ownRecorder = SignalRecorder<ChannelMemberListState>()
        let otherRecorder = SignalRecorder<ChannelMemberListState>()
        let ownDisposable = channelMemberListStateWithPeerUpdates(postbox: self.fixture.postbox, state: state).start(next: ownRecorder.record)
        let otherDisposable = channelMemberListStateWithPeerUpdates(postbox: otherFixture.postbox, state: state).start(next: otherRecorder.record)
        defer {
            ownDisposable.dispose()
            otherDisposable.dispose()
        }
        ownRecorder.wait(timeout: 2.0) { !$0.isEmpty }
        otherRecorder.wait(timeout: 2.0) { !$0.isEmpty }
        let ownInitial = try XCTUnwrap(ownRecorder.values.last?.list.first)
        let otherInitial = try XCTUnwrap(otherRecorder.values.last?.list.first)
        let ownPresence = try XCTUnwrap(ownInitial.presences[self.peerId] as? TelegramUserPresence)
        let otherPresence = try XCTUnwrap(otherInitial.presences[self.peerId] as? TelegramUserPresence)
        XCTAssertEqual(ownPresence.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: false))
        XCTAssertEqual(otherPresence.localPrivacyPresentation(relativeTo: self.date).status, .present(until: Int32.max))
        XCTAssertNotEqual(ownInitial, otherInitial)

        self.replay([.UpdatePeerActivity(self.peerId, self.date)])
        ownRecorder.wait(timeout: 2.0) { ($0.last?.list.first?.presences[self.peerId] as? TelegramUserPresence)?.lastActivity == self.date }
        XCTAssertEqual((otherRecorder.values.last?.list.first?.presences[self.peerId] as? TelegramUserPresence)?.lastActivity, 0)
        let beforePolicyChange = try XCTUnwrap(ownRecorder.values.last?.list.first)
        let beforePresence = try XCTUnwrap(beforePolicyChange.presences[self.peerId] as? TelegramUserPresence)
        settings.update(accountPeerId: self.accountId) { $0.approximatePeerIds = [] }
        self.fixture.transaction { $0.invalidateLocalPeerPresentation(peerIds: [self.peerId]) }
        ownRecorder.wait(timeout: 2.0) { states in
            guard let latest = states.last?.list.first else { return false }
            return latest != beforePolicyChange
        }
        let afterPolicyChange = try XCTUnwrap(ownRecorder.values.last?.list.first)
        let afterPresence = try XCTUnwrap(afterPolicyChange.presences[self.peerId] as? TelegramUserPresence)
        XCTAssertEqual(beforePresence.status, afterPresence.status)
        XCTAssertEqual(beforePresence.lastActivity, afterPresence.lastActivity)
        XCTAssertFalse(beforePresence.isEqual(to: afterPresence), "raw-equal presences with a new local policy must reach the member-list diff")
        XCTAssertEqual(afterPresence.localPrivacyPresentation(relativeTo: self.date).status, .present(until: Int32.max))
        XCTAssertEqual(otherPresence.localPrivacyPresentation(relativeTo: self.date).status, .present(until: Int32.max))
    }

    private func startService(rules: [Api.PrivacyRule], configure: ((ScriptedServer) -> Void)? = nil) {
        let server = ScriptedServer()
        server.always("account.getPrivacy", { _ in .result(Api.account.PrivacyRules.privacyRules(.init(rules: rules, chats: [], users: []))) })
        configure?(server)
        let network = Network.makeForTesting(engine: server, basePath: self.fixture.basePath + "/network", encryptionProvider: UnusedEncryptionProvider())
        network.shouldKeepConnection.set(.single(true))
        self.server = server
        self.network = network
        let manager = self.fixture.makeStateManager(network: network)
        self.service = managedLocalPresencePrivacy(accountPeerId: self.accountId, postbox: self.fixture.postbox, network: network, stateManager: manager, foreground: .single(true)).start()
    }

    private func makeAccountPremium() {
        let own = TelegramUser(id: self.accountId, accessHash: nil, firstName: "Account", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [.isPremium], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        self.fixture.seedPeers([own])
    }

    func testEveryPrivacyRuleRetainsItsDecisionAfterPostboxPersistence() throws {
        let userId = self.peerId.id._internalGetInt64Value()
        let target = LocalPresencePrivacyTarget(id: self.peerId, isContact: true, isCloseFriend: true, isPremium: true, isBot: true)
        let cases: [(LocalPresencePrivacyRule, Bool)] = [
            (.allowAll, true), (.denyAll, false),
            (.contacts(true), true), (.contacts(false), false),
            (.users(true, [userId]), true), (.users(false, [userId]), false),
            (.chatParticipants(true, [9]), true), (.chatParticipants(false, [9]), false),
            (.closeFriends, true), (.premium, true),
            (.bots(true), true), (.bots(false), false)
        ]
        for (rule, expected) in cases {
            self.fixture.transaction {
                updateLocalPresencePrivacy(transaction: $0, rules: [rule, expected ? .denyAll : .allowAll])
            }
            let stored = try XCTUnwrap(self.fixture.transaction {
                $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)
            } ?? nil)
            XCTAssertEqual(stored.rules, [rule, expected ? .denyAll : .allowAll], "\(rule)")
            XCTAssertEqual(localPresencePrivacyAllows(stored.rules, target: target, membership: { $0 == 9 }), expected, "\(rule)")
        }
    }

    func testAccountLifecycleRefreshesContactsRulesTogglesAndPreservesRawBytes() throws {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        let encoder = PostboxEncoder()
        try XCTUnwrap(self.presence()).encode(encoder)
        let originalBytes = encoder.makeData()
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [.privacyValueAllowContacts])
        let views = self.fixture.observe(self.fixture.postbox.peerView(id: self.peerId))
        views.wait { !$0.isEmpty }
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually {
            return self.server?.requests.contains(where: { $0.name == "account.getPrivacy" }) == true && self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rules } == [.contacts(true)]
        }
        XCTAssertEqual(self.presence()?.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: true))
        let beforeContact = views.values.count
        let beforePresence = views.values.last?.peerPresences[self.peerId]
        self.fixture.transaction { $0.replaceContactPeerIds([self.peerId]) }
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        views.wait { $0.count > beforeContact }
        self.fixture.eventually {
            guard let beforePresence, let after = views.values.last?.peerPresences[self.peerId] else { return false }
            return !beforePresence.isEqual(to: after)
        }
        self.fixture.transaction { $0.replaceContactPeerIds([]) }
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }

        let update = Api.Update.updatePrivacy(.init(key: .privacyKeyStatusTimestamp, rules: [.privacyValueAllowUsers(.init(users: [self.peerId.id._internalGetInt64Value()])), .privacyValueDisallowAll]))
        self.replay(updates: [update])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        let deny = Api.Update.updatePrivacy(.init(key: .privacyKeyStatusTimestamp, rules: [.privacyValueDisallowAll]))
        self.replay(updates: [deny])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = false }
        XCTAssertEqual(self.presence()?.localPrivacyPresentation(relativeTo: self.date).status, .present(until: Int32.max))
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }
        encoder.reset()
        try XCTUnwrap(self.presence()).encode(encoder)
        XCTAssertEqual(encoder.makeData(), originalBytes)
        XCTAssertTrue((self.fixture.transaction { $0.getPeer(self.accountId) as? TelegramUser } ?? nil)?.isPremiumForServer == true)
        XCTAssertFalse(self.server?.requests.contains(where: { $0.name == "account.setPrivacy" }) ?? true)
    }

    func testChatParticipantRulesRefreshFromRealMembershipRPCAndPushedInvalidation() {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        let channel = StateSyncFixture.channelPeerId(7)
        self.fixture.seedChannel(StateSyncFixture.makeChannel(id: channel, accessHash: 1, title: "Privacy group", isBroadcast: false), state: nil)
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [.privacyValueDisallowChatParticipants(.init(chats: [7])), .privacyValueAllowAll], configure: { server in
            server.always("channels.getParticipant", { _ in .result(Api.channels.ChannelParticipant.channelParticipant(.init(participant: .channelParticipant(.init(flags: 0, userId: self.peerId.id._internalGetInt64Value(), date: self.date, subscriptionUntilDate: nil, rank: nil)), chats: [], users: []))) })
        })
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually { self.server?.requests.contains(where: { $0.name == "channels.getParticipant" }) == true }
        XCTAssertEqual(self.presence()?.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: true))
        self.server?.always("channels.getParticipant", { _ in .result(Api.channels.ChannelParticipant.channelParticipant(.init(participant: .channelParticipantLeft(.init(peer: .peerUser(.init(userId: self.peerId.id._internalGetInt64Value())))), chats: [], users: []))) })
        let membershipUpdate = Api.Update.updateChannelParticipant(.init(flags: 0, channelId: 7, date: self.date, actorId: self.accountId.id._internalGetInt64Value(), userId: self.peerId.id._internalGetInt64Value(), prevParticipant: nil, newParticipant: nil, invite: nil, qts: 6))
        self.replay(updates: [membershipUpdate])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        self.server?.always("channels.getParticipant", { _ in .error(code: 400, text: "CHAT_ADMIN_REQUIRED") })
        self.replay(updates: [membershipUpdate])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }
        XCTAssertFalse(self.server?.requests.contains(where: { $0.name == "account.setPrivacy" }) ?? true)
    }

    func testPersistedPrivacyIsAvailableAtServiceStartupWhileRealRefreshIsPending() {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        self.fixture.transaction { updateLocalPresencePrivacy(transaction: $0, rules: [.users(true, [self.peerId.id._internalGetInt64Value()]), .denyAll]) }
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [], configure: { server in server.always("account.getPrivacy", { _ in .hold }) })
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        self.fixture.eventually { self.server?.heldNames.contains("account.getPrivacy") == true }
        // The pending RPC remains pending: no cache-only/fabricated success is returned to it.
        XCTAssertEqual(self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rules } ?? nil, [.users(true, [self.peerId.id._internalGetInt64Value()]), .denyAll])
    }

    private func basicGroupResponse(member: Bool) -> Api.messages.ChatFull {
        let participants: [Api.ChatParticipant] = member ? [.chatParticipantCreator(.init(flags: 0, userId: self.peerId.id._internalGetInt64Value(), rank: nil))] : []
        let notify = Api.PeerNotifySettings.peerNotifySettings(.init(flags: 0, showPreviews: nil, silent: nil, muteUntil: nil, iosSound: nil, androidSound: nil, otherSound: nil, storiesMuted: nil, storiesHideSender: nil, storiesIosSound: nil, storiesAndroidSound: nil, storiesOtherSound: nil))
        let full = Api.ChatFull.chatFull(.init(flags: 0, id: 9, about: "", participants: .chatParticipants(.init(chatId: 9, participants: participants, version: 1)), chatPhoto: nil, notifySettings: notify, exportedInvite: nil, botInfo: nil, pinnedMsgId: nil, folderId: nil, call: nil, ttlPeriod: nil, groupcallDefaultJoinAs: nil, themeEmoticon: nil, requestsPending: nil, recentRequesters: nil, availableReactions: nil, reactionsLimit: nil))
        return .chatFull(.init(fullChat: full, chats: [], users: []))
    }

    func testBasicGroupAllowExceptionIsResolvedAndRemovedWithMembership() {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        let groupId = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(9))
        let group = TelegramGroup(id: groupId, title: "Privacy group", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: nil, creationDate: 0, version: 0)
        self.fixture.seedPeers([group])
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [.privacyValueAllowChatParticipants(.init(chats: [9])), .privacyValueDisallowAll], configure: { server in
            server.always("messages.getFullChat", { _ in .result(self.basicGroupResponse(member: true)) })
        })
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        XCTAssertTrue(self.server?.requests.contains(where: { $0.name == "messages.getFullChat" }) == true)
        self.server?.always("messages.getFullChat", { _ in .result(self.basicGroupResponse(member: false)) })
        self.replay(updates: [.updateChatParticipantDelete(.init(chatId: 9, userId: self.peerId.id._internalGetInt64Value(), version: 2))])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }
    }

    func testObservingSecondPeerKeepsFirstMembershipWhileOnlyNewRequestIsHeld() throws {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        let channel = StateSyncFixture.channelPeerId(7)
        self.fixture.seedChannel(StateSyncFixture.makeChannel(id: channel, accessHash: 1, title: "Privacy group", isBroadcast: false), state: nil)
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [.privacyValueAllowChatParticipants(.init(chats: [7])), .privacyValueDisallowAll], configure: { server in
            server.always("channels.getParticipant", { _ in .result(Api.channels.ChannelParticipant.channelParticipant(.init(participant: .channelParticipant(.init(flags: 0, userId: self.peerId.id._internalGetInt64Value(), date: self.date, subscriptionUntilDate: nil, rank: nil)), chats: [], users: []))) })
        })
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        let requestCount = self.server?.requests.filter { $0.name == "channels.getParticipant" }.count ?? 0
        self.server?.always("channels.getParticipant", { _ in .hold })
        let secondId = StateSyncFixture.userPeerId(2001)
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: secondId, accessHash: 1, firstName: "Second")])
        self.fixture.transaction {
            $0.updatePeerPresencesInternal(presences: [secondId: TelegramUserPresence(status: .present(until: Int32.max), lastActivity: 0)], merge: { _, updated in updated })
        }
        let second = try XCTUnwrap(self.fixture.transaction { $0.getPeerPresence(peerId: secondId) as? TelegramUserPresence } ?? nil)
        XCTAssertEqual(second.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: true))
        self.fixture.eventually { self.server?.heldNames.contains("channels.getParticipant") == true }
        XCTAssertEqual(self.server?.requests.filter { $0.name == "channels.getParticipant" }.count, requestCount + 1)
        XCTAssertEqual(self.presence()?.localPrivacyPresentation(relativeTo: self.date).status, .present(until: Int32.max))
    }

    func testCompleteCachedBasicGroupParticipantsNeedNoMembershipRPC() {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        let groupId = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(9))
        self.fixture.seedPeers([TelegramGroup(id: groupId, title: "Cached group", photo: [], participantCount: 2, role: .member, membership: .Member, flags: [], defaultBannedRights: nil, migrationReference: nil, creationDate: 0, version: 0)])
        self.fixture.transaction { transaction in
            transaction.updatePeerCachedData(peerIds: [groupId], update: { _, _ in CachedGroupData().withUpdatedParticipants(CachedGroupParticipants(participants: [.creator(id: self.peerId, rank: nil)], version: 1)) })
        }
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [.privacyValueAllowChatParticipants(.init(chats: [9])), .privacyValueDisallowAll])
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        XCTAssertFalse(self.server?.requests.contains(where: { $0.name == "messages.getFullChat" || $0.name == "channels.getParticipant" }) ?? true)
        self.replay(updates: [.updateChatParticipantDelete(.init(chatId: 9, userId: self.peerId.id._internalGetInt64Value(), version: 2))])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }
        XCTAssertFalse(self.server?.requests.contains(where: { $0.name == "messages.getFullChat" || $0.name == "channels.getParticipant" }) ?? true)
    }

    func testNewAccountLifecycleDiscardsPriorDerivedAllowWhilePrivacyRefreshIsHeld() {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        let _ = LocalPrivacySettings.shared.updatePresencePrivacy(accountPeerId: self.accountId, accountIsPremium: true, sharesPresence: [self.peerId: true])
        XCTAssertEqual(self.presence()?.localPrivacyPresentation(relativeTo: self.date).status, .present(until: Int32.max))
        self.startService(rules: [], configure: { server in server.always("account.getPrivacy", { _ in .hold }) })
        XCTAssertEqual(self.presence()?.localPrivacyPresentation(relativeTo: self.date).status, .recently(isHidden: true))
        self.fixture.eventually { self.server?.heldNames.contains("account.getPrivacy") == true }
        XCTAssertTrue(LocalPrivacySettings.shared.current(accountPeerId: self.accountId).hideOwnPremium)
    }

    private func privacyResponse(_ rules: [Api.PrivacyRule]) -> Api.account.PrivacyRules {
        return .privacyRules(.init(rules: rules, chats: [], users: []))
    }

    func testMembershipPushCannotDiscardInitialPrivacyReadButNewerRulesPushWins() {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [], configure: { server in server.always("account.getPrivacy", { _ in .hold }) })
        let _ = self.presence()?.localPrivacyPresentation(relativeTo: self.date)
        self.fixture.eventually { self.server?.heldNames.contains("account.getPrivacy") == true }
        self.replay(updates: [.updateChatParticipantDelete(.init(chatId: 7, userId: self.peerId.id._internalGetInt64Value(), version: 2))])
        XCTAssertTrue(self.server?.release("account.getPrivacy", with: .result(self.privacyResponse([.privacyValueAllowAll]))) == true)
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .present(until: Int32.max) }
        XCTAssertEqual(self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rulesVersion }, 0)

        // Re-enter foreground/enabled refresh with the same real service, leaving its GET held.
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = false }
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.fixture.eventually { self.server?.heldNames.contains("account.getPrivacy") == true }
        self.replay(updates: [.updatePrivacy(.init(key: .privacyKeyStatusTimestamp, rules: [.privacyValueDisallowAll]))])
        XCTAssertTrue(self.server?.release("account.getPrivacy", with: .result(self.privacyResponse([.privacyValueAllowAll]))) == true)
        self.server?.flush()
        XCTAssertEqual(self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rules } ?? nil, [.denyAll])
        self.fixture.eventually { self.presence()?.localPrivacyPresentation(relativeTo: self.date).status == .recently(isHidden: true) }
    }

    func testBackgroundReadCannotDefeatSuccessfulSetAndNewerPushStillWins() throws {
        self.makeAccountPremium()
        self.seedPresence(.present(until: Int32.max))
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.hideOwnPremium = true }
        self.startService(rules: [], configure: { server in
            server.always("account.getPrivacy", { _ in .hold })
            server.always("account.setPrivacy", { _ in .hold })
        })
        let network = try XCTUnwrap(self.network)
        self.fixture.eventually { self.server?.heldNames.contains("account.getPrivacy") == true }
        let firstCompleted = self.expectation(description: "real setPrivacy completed")
        let first = _internal_updateSelectiveAccountPrivacySettings(accountPeerId: self.accountId, postbox: self.fixture.postbox, network: network, type: .presence, settings: .disableEveryone(enableFor: [:], enableForCloseFriends: false, enableForPremium: false, enableForBots: false)).start(completed: { firstCompleted.fulfill() })
        defer { first.dispose() }
        self.fixture.eventually { self.server?.heldNames.contains("account.setPrivacy") == true }
        XCTAssertTrue(self.server?.release("account.getPrivacy", with: .result(self.privacyResponse([.privacyValueAllowAll]))) == true)
        self.fixture.eventually { (self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rules } ?? nil) == [.allowAll] }
        XCTAssertTrue(self.server?.release("account.setPrivacy", with: .result(self.privacyResponse([.privacyValueDisallowAll]))) == true)
        self.wait(for: [firstCompleted], timeout: 5)
        XCTAssertEqual(self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rules } ?? nil, [.denyAll])

        let secondCompleted = self.expectation(description: "older successful SET cannot overwrite newer pushed rules")
        let second = _internal_updateSelectiveAccountPrivacySettings(accountPeerId: self.accountId, postbox: self.fixture.postbox, network: network, type: .presence, settings: .enableEveryone(disableFor: [:])).start(completed: { secondCompleted.fulfill() })
        defer { second.dispose() }
        self.fixture.eventually { self.server?.heldNames.contains("account.setPrivacy") == true }
        let allowedId = self.peerId.id._internalGetInt64Value()
        self.replay(updates: [.updatePrivacy(.init(key: .privacyKeyStatusTimestamp, rules: [.privacyValueAllowUsers(.init(users: [allowedId])), .privacyValueDisallowAll]))])
        XCTAssertTrue(self.server?.release("account.setPrivacy", with: .result(self.privacyResponse([.privacyValueAllowAll]))) == true)
        self.wait(for: [secondCompleted], timeout: 5)
        XCTAssertEqual(self.fixture.transaction { $0.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rules } ?? nil, [.users(true, [allowedId]), .denyAll])
    }
}
