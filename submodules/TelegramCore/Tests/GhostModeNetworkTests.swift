import Foundation
import XCTest
import Postbox
import SwiftSignalKit
import MtProtoKit
import TelegramApi
@testable import TelegramCore

/// Real Network and managed-operation consumers over the existing scripted engine and
/// on-disk Postbox. No generated API stubs and no pretend successful read responses.
final class GhostModeNetworkTests: XCTestCase {
    private var fixture: StateSyncFixture!
    private var server: ScriptedServer!
    private var network: Network!
    private var manager: AccountStateManager?
    private var disposables: [Disposable] = []
    private var previousPreferences: GhostModePreferences!
    private let account = StateSyncFixture.accountPeerId
    private let peer = StateSyncFixture.userPeerId(991003001)
    private var inputPeer: Api.InputPeer { return .inputPeerUser(.init(userId: 991003001, accessHash: 1)) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.previousPreferences = GhostModeSettings.shared.current(accountPeerId: self.account)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0 = GhostModePreferences() }
        self.fixture = try StateSyncFixture(name: "ghost", profile: .notificationExtension)
        self.fixture.seedAccount(state: AuthorizedAccountState.State(pts: 100, qts: 5, date: 1700000000, seq: 10))
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: self.peer, accessHash: 1, firstName: "Peer")])
        self.fixture.seedChat(peerId: self.peer)
        self.server = ScriptedServer()
        self.network = Network.makeForTesting(engine: self.server, basePath: self.fixture.basePath + "/network", encryptionProvider: UnusedEncryptionProvider())
        self.network.configureGhostMode(accountPeerId: self.account)
    }

    override func tearDown() {
        for disposable in self.disposables { disposable.dispose() }
        self.disposables = []
        self.server?.dropHeld()
        self.manager = nil
        self.network = nil
        if let fixture = self.fixture { XCTAssertTrue(fixture.close(), "ghost operation retained Postbox") }
        self.fixture = nil
        self.server = nil
        if let previous = self.previousPreferences {
            GhostModeSettings.shared.update(accountPeerId: self.account) { $0 = previous }
        }
        super.tearDown()
    }

    private func suppress<T>(_ data: (FunctionDescription, Buffer, DeserializeFunctionResponse<T>), file: StaticString = #filePath, line: UInt = #line) {
        var values = 0
        var completed = false
        let disposable = self.network.request(data).start(next: { _ in values += 1 }, error: { error in
            XCTFail("suppression is not a server error: \(error)", file: file, line: line)
        }, completed: { completed = true })
        disposable.dispose()
        XCTAssertTrue(completed, data.0.name, file: file, line: line)
        XCTAssertEqual(values, 0, "must not fabricate an API result", file: file, line: line)
    }

    func testMessageAndStoryReceiptFamiliesNeverReachTheWire() {
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true; $0.dontReadStories = true }
        let channel = Api.InputChannel.inputChannel(.init(channelId: 21, accessHash: 1))
        self.suppress(Api.functions.messages.readHistory(peer: self.inputPeer, maxId: 10))
        self.suppress(Api.functions.channels.readHistory(channel: channel, maxId: 10))
        self.suppress(Api.functions.messages.readDiscussion(peer: self.inputPeer, msgId: 1, readMaxId: 10))
        self.suppress(Api.functions.messages.readSavedHistory(parentPeer: self.inputPeer, peer: self.inputPeer, maxId: 10))
        self.suppress(Api.functions.messages.readMessageContents(id: [10]))
        self.suppress(Api.functions.channels.readMessageContents(channel: channel, id: [10]))
        self.suppress(Api.functions.messages.readEncryptedHistory(peer: .inputEncryptedChat(.init(chatId: 21, accessHash: 1)), maxDate: 1700000000))
        self.suppress(Api.functions.messages.readReactions(flags: 0, peer: self.inputPeer, topMsgId: nil, savedPeerId: nil))
        self.suppress(Api.functions.messages.readPollVotes(flags: 0, peer: self.inputPeer, topMsgId: nil))
        self.suppress(Api.functions.messages.getMessagesViews(peer: self.inputPeer, id: [10], increment: .boolTrue))
        self.suppress(Api.functions.stories.readStories(peer: self.inputPeer, maxId: 10))
        self.suppress(Api.functions.stories.incrementStoryViews(peer: self.inputPeer, id: [10]))
        XCTAssertEqual(self.server.requestNames, [])
        XCTAssertEqual(self.fixture.accountState()?.state?.pts, 100)
    }

    func testTypingGateIncludesRecordingUploadsSecretChatsAndLiveDraftActions() {
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontSendTyping = true }
        let actions: [Api.SendMessageAction] = [
            .sendMessageTypingAction, .sendMessageRecordAudioAction, .sendMessageRecordRoundAction,
            .sendMessageUploadPhotoAction(.init(progress: 30)), .sendMessageUploadDocumentAction(.init(progress: 30)),
            .sendMessageUploadVideoAction(.init(progress: 30)), .sendMessageUploadRoundAction(.init(progress: 30)),
            .sendMessageGamePlayAction, .sendMessageChooseStickerAction,
            .sendMessageTextDraftAction(.init(flags: 0, randomId: 5, text: .textWithEntities(.init(text: "draft", entities: [])))),
            .sendMessageRichMessageDraftAction(.init(flags: 0, randomId: 5, richMessage: .richMessage(.init(flags: 0, blocks: [], photos: [], documents: [])))),
            .sendMessageStopDraftAction(.init(randomId: 5)), .sendMessageCancelAction
        ]
        for action in actions {
            self.suppress(Api.functions.messages.setTyping(flags: 0, peer: self.inputPeer, topMsgId: nil, action: action))
        }
        self.suppress(Api.functions.messages.setEncryptedTyping(peer: .inputEncryptedChat(.init(chatId: 21, accessHash: 1)), typing: .boolTrue))
        XCTAssertEqual(self.server.requestNames, [])
    }

    func testOnlineBlockingStillAllowsOfflineStateSyncAndDeliberateMessages() {
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0 = GhostModePreferences(dontReadMessages: true, dontReadStories: true, dontSendOnline: true, dontSendTyping: true, goOfflineAutomatically: true) }
        self.suppress(Api.functions.account.updateStatus(offline: .boolFalse))
        self.server.on("account.updateStatus", .result(Api.Bool.boolTrue))
        self.disposables.append(self.network.request(Api.functions.account.updateStatus(offline: .boolTrue)).start())
        self.disposables.append(self.network.request(Api.functions.updates.getState()).start())
        self.disposables.append(self.network.request(Api.functions.messages.sendMessage(flags: 0, peer: self.inputPeer, replyTo: nil, message: "hello", randomId: 99, replyMarkup: nil, entities: nil, scheduleDate: nil, scheduleRepeatPeriod: nil, sendAs: nil, quickReplyShortcut: nil, effect: nil, allowPaidStars: nil, suggestedPost: nil, richMessage: nil)).start())
        XCTAssertEqual(self.server.requestNames, ["account.updateStatus", "updates.getState", "messages.sendMessage"])
        XCTAssertEqual(self.server.requests.first?.payload, Api.functions.account.updateStatus(offline: .boolTrue).1.makeData())
    }

    func testLiveToggleCancelsPendingRequestsIncludingAdditionalInfoWithoutReplaying() {
        let readCompleted = expectation(description: "pending read retired")
        let typingCompleted = expectation(description: "additional-info typing retired")
        var results = 0
        let read = self.network.request(Api.functions.messages.readMessageContents(id: [10])).start(next: { _ in results += 1 }, completed: { readCompleted.fulfill() })
        let typing = self.network.requestWithAdditionalInfo(Api.functions.messages.setTyping(flags: 0, peer: self.inputPeer, topMsgId: nil, action: .sendMessageTypingAction), info: [.progress, .acknowledgement]).start(next: { _ in results += 1 }, completed: { typingCompleted.fulfill() })
        defer { read.dispose(); typing.dispose() }
        XCTAssertEqual(self.server.requestNames.count, 2)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true; $0.dontSendTyping = true }
        wait(for: [readCompleted, typingCompleted], timeout: 1.0)
        self.server.flush()
        XCTAssertEqual(Set(self.server.cancelled), Set([0, 1]))
        XCTAssertEqual(results, 0)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0 = GhostModePreferences() }
        self.server.flush()
        XCTAssertEqual(self.server.requestNames.count, 2, "retired requests must not resume")
        self.disposables.append(self.network.request(Api.functions.messages.setTyping(flags: 0, peer: self.inputPeer, topMsgId: nil, action: .sendMessageTypingAction)).start())
        XCTAssertEqual(self.server.requestNames.count, 3, "new activity resumes immediately")
    }

    func testRequestCreatedDuringGhostCannotLeakWhenStartedAfterDisabling() {
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        let read = self.network.request(Api.functions.messages.readHistory(peer: self.inputPeer, maxId: 10))
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = false }
        var completed = false
        let disposable = read.start(completed: { completed = true })
        disposable.dispose()
        XCTAssertTrue(completed)
        XCTAssertEqual(self.server.requestNames, [])
    }

    func testReadOnlyViewMetadataAndAnEarlyEngineReplyStillWork() {
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        self.disposables.append(self.network.request(Api.functions.messages.getMessagesViews(peer: self.inputPeer, id: [10], increment: .boolFalse)).start())
        XCTAssertEqual(self.server.requestNames, ["messages.getMessagesViews"])
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = false }
        let completed = expectation(description: "engine responds before add returns")
        self.server.on("messages.readMessageContents", .result(Api.messages.AffectedMessages.affectedMessages(.init(pts: 101, ptsCount: 1))))
        self.server.answerBeforeCallerContinues("messages.readMessageContents", after: {})
        self.disposables.append(self.network.request(Api.functions.messages.readMessageContents(id: [10])).start(next: { value in
            guard case let .affectedMessages(result) = value else { return }
            XCTAssertEqual(result.pts, 101)
            XCTAssertEqual(result.ptsCount, 1)
        }, error: { _ in XCTFail("early reply failed") }, completed: { completed.fulfill() }))
        wait(for: [completed], timeout: 1.0)
    }

    func testNotificationAndContentReadOriginsPreserveRawStateAndNeverQueueGhostReads() throws {
        let id = MessageId(peerId: self.peer, namespace: Namespaces.Message.Cloud, id: 1)
        self.fixture.transaction { transaction in
            let message = StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1700000000, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.peer, text: "voice", attributes: [ConsumableContentMessageAttribute(consumed: false), AutoremoveTimeoutMessageAttribute(timeout: 30, countdownBeginTime: nil)], media: [])
            let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
        }
        self.fixture.seedReadState(peerId: self.peer, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: 1, count: 1)
        self.manager = self.fixture.makeStateManager(network: self.network)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        XCTAssertEqual(self.fixture.wait(_internal_applyMaxReadMessageIdInteractively(postbox: self.fixture.postbox, stateManager: try XCTUnwrap(self.manager), messageId: id)), false)
        self.fixture.transaction { transaction in
            _internal_readPeerHistoryToTopInteractively(transaction: transaction, peer: transaction.getPeer(self.peer)!, principalNamespace: Namespaces.Message.Cloud)
        }
        let _ = self.fixture.wait(_internal_markMessageContentAsConsumedInteractively(postbox: self.fixture.postbox, messageId: id))
        XCTAssertEqual(self.fixture.combinedReadState(self.peer)?.count, 1)
        XCTAssertFalse(try XCTUnwrap(self.fixture.message(id)?.attributes.compactMap { $0 as? ConsumableContentMessageAttribute }.first).consumed)
        XCTAssertNil(self.fixture.message(id)?.attributes.compactMap { $0 as? AutoremoveTimeoutMessageAttribute }.first?.countdownBeginTime)
        XCTAssertTrue(self.operationEntries(OperationLogTags.SynchronizeConsumeMessageContents).isEmpty)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = false }
        XCTAssertNil((self.fixture.wait(self.fixture.postbox.synchronizePeerReadStatesView())?.operations[self.peer]))
        XCTAssertEqual(self.server.requestNames, [])
        XCTAssertEqual(self.fixture.wait(_internal_applyMaxReadMessageIdInteractively(postbox: self.fixture.postbox, stateManager: try XCTUnwrap(self.manager), messageId: id)), true)
        XCTAssertEqual(self.fixture.combinedReadState(self.peer)?.count, 0)
    }

    private func operationEntries(_ tag: PeerOperationLogTag) -> [PeerMergedOperationLogEntry] {
        return self.fixture.wait(self.fixture.postbox.mergedOperationLogView(tag: tag, limit: 100))?.entries ?? []
    }

    func testInstalledReadActionLeavesNewIncomingMessagesAndMentionsUnreadDuringGhost() throws {
        self.manager = self.fixture.makeStateManager(network: self.network)
        self.disposables.append(_internal_installInteractiveReadMessagesAction(postbox: self.fixture.postbox, stateManager: try XCTUnwrap(self.manager), peerId: self.peer, threadId: nil))
        self.fixture.seedReadState(peerId: self.peer, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: 0, count: 0)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        let id = MessageId(peerId: self.peer, namespace: Namespaces.Message.Cloud, id: 1)
        self.fixture.transaction { transaction in
            let message = StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1700000000, flags: [.Incoming], tags: [.unseenPersonalMessage], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.peer, text: "mention", attributes: [ConsumablePersonalMentionMessageAttribute(consumed: false, pending: false)], media: [])
            let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
        }
        XCTAssertEqual(self.fixture.combinedReadState(self.peer)?.count, 1)
        let mention = try XCTUnwrap(self.fixture.message(id)?.attributes.compactMap { $0 as? ConsumablePersonalMentionMessageAttribute }.first)
        XCTAssertFalse(mention.consumed)
        XCTAssertFalse(mention.pending)
        XCTAssertEqual(self.fixture.transaction { $0.getPendingMessageAction(type: .consumeUnseenPersonalMessage, id: id) == nil }, true)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = false }
        XCTAssertNil(self.fixture.wait(self.fixture.postbox.synchronizePeerReadStatesView())?.operations[self.peer])
        XCTAssertEqual(self.fixture.combinedReadState(self.peer)?.count, 1)
        XCTAssertEqual(self.server.requestNames, [])
    }

    func testPendingHistoryPushIsRetiredWithoutValidationLoopOrRawStateRewrite() throws {
        self.fixture.storeMessage(peerId: self.peer, id: 1, timestamp: 1700000000, authorId: self.peer, text: "read before ghost")
        self.fixture.seedReadState(peerId: self.peer, maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: 1, count: 1)
        self.fixture.transaction { transaction in
            let _ = transaction.applyInteractiveReadMaxIndex(MessageIndex(id: MessageId(peerId: self.peer, namespace: Namespaces.Message.Cloud, id: 1), timestamp: 1700000000))
        }
        XCTAssertNotNil(self.fixture.wait(self.fixture.postbox.synchronizePeerReadStatesView())?.operations[self.peer])
        self.manager = self.fixture.makeStateManager(network: self.network)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        let retired = expectation(description: "history push retires")
        let disposable = synchronizePeerReadState(network: self.network, postbox: self.fixture.postbox, stateManager: try XCTUnwrap(self.manager), peerId: self.peer, push: true, validate: true).start(error: { _ in XCTFail("suppressed push requested retry") }, completed: { retired.fulfill() })
        defer { disposable.dispose() }
        wait(for: [retired], timeout: 2.0)
        XCTAssertNil(self.fixture.wait(self.fixture.postbox.synchronizePeerReadStatesView())?.operations[self.peer])
        XCTAssertEqual(self.fixture.transaction { $0.getPeerReadStates(self.peer)?.first(where: { $0.0 == Namespaces.Message.Cloud })?.1 } ?? nil, PeerReadState.idBased(maxIncomingReadId: 1, maxOutgoingReadId: 0, maxKnownId: 1, count: 0, markedUnread: false))
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = false }
        self.disposables.append(managedSynchronizePeerReadStates(network: self.network, postbox: self.fixture.postbox, stateManager: try XCTUnwrap(self.manager)).start())
        self.server.flush()
        XCTAssertEqual(self.server.requestNames, [])
        XCTAssertEqual(self.fixture.accountState()?.state?.pts, 100)
    }

    func testExistingPendingConsumersRetireReadsWithoutFakePtsOrDeferredReplay() throws {
        let id = MessageId(peerId: self.peer, namespace: Namespaces.Message.Cloud, id: 1)
        self.fixture.transaction { transaction in
            addSynchronizeConsumeMessageContentsOperation(transaction: transaction, messageIds: [id])
            addSynchronizeMarkAllUnseenPersonalMessagesOperation(transaction: transaction, peerId: self.peer, maxId: 1)
            addSynchronizeMarkAllUnseenReactionsOperation(transaction: transaction, peerId: self.peer, maxId: 1, threadId: nil)
            addSynchronizeMarkAllUnseenPollVotesOperation(transaction: transaction, peerId: self.peer, maxId: 1, threadId: nil)
            _internal_addSynchronizeViewStoriesOperation(peerId: self.peer, storyId: 1, transaction: transaction)
            transaction.setPendingMessageAction(type: .consumeUnseenPersonalMessage, id: id, action: ConsumePersonalMessageAction())
            transaction.setPendingMessageAction(type: .readReactionOrPollVote, id: id, action: ReadReactionAction())
        }
        self.manager = self.fixture.makeStateManager(network: self.network)
        let manager = try XCTUnwrap(self.manager)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true; $0.dontReadStories = true }
        self.disposables.append(managedSynchronizeConsumeMessageContentOperations(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        self.disposables.append(managedSynchronizeMarkAllUnseenPersonalMessagesOperations(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        self.disposables.append(managedSynchronizeMarkAllUnseenReactionsOperations(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        self.disposables.append(managedSynchronizeMarkAllUnseenPollVotesOperations(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        self.disposables.append(managedSynchronizeViewStoriesOperations(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        self.disposables.append(managedConsumePersonalMessagesActions(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        self.disposables.append(managedReadReactionOrPollVoteActions(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start())
        let tags = [OperationLogTags.SynchronizeConsumeMessageContents, OperationLogTags.SynchronizeMarkAllUnseenPersonalMessages, OperationLogTags.SynchronizeMarkAllUnseenReactions, OperationLogTags.SynchronizeMarkAllUnseenPollVotes, OperationLogTags.SynchronizeViewStories]
        for tag in tags {
            let _ = self.fixture.wait(self.fixture.postbox.mergedOperationLogView(tag: tag, limit: 100) |> filter { $0.entries.isEmpty }, timeout: 2.0)
            XCTAssertTrue(self.operationEntries(tag).isEmpty)
        }
        self.fixture.eventually(timeout: 2.0) {
            return self.fixture.transaction { transaction in
                return transaction.getPendingMessageAction(type: .consumeUnseenPersonalMessage, id: id) == nil && transaction.getPendingMessageAction(type: .readReactionOrPollVote, id: id) == nil
            } ?? false
        }
        XCTAssertEqual(self.fixture.accountState()?.state?.pts, 100)
        XCTAssertEqual(self.server.requestNames, [])
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0 = GhostModePreferences() }
        self.server.flush()
        for tag in tags { XCTAssertTrue(self.operationEntries(tag).isEmpty) }
        XCTAssertEqual(self.server.requestNames, [])
    }

    func testSecretReadOriginDoesNotReserveSequenceAndPendingReadKeepsItsSlotAsNoop() throws {
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(991003002))
        let state = SecretChatState(role: .creator, embeddedState: .basicLayer, keychain: SecretChatKeychain(keys: []), keyFingerprint: nil, messageAutoremoveTimeout: nil)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        self.fixture.transaction { transaction in
            let before = transaction.operationLogGetNextEntryLocalIndex(peerId: secret, tag: OperationLogTags.SecretOutgoing)
            XCTAssertEqual(addSecretChatOutgoingOperation(transaction: transaction, peerId: secret, operation: .readMessagesContent(layer: .layer144, actionGloballyUniqueId: 55, globallyUniqueIds: [77]), state: state), state)
            XCTAssertEqual(transaction.operationLogGetNextEntryLocalIndex(peerId: secret, tag: OperationLogTags.SecretOutgoing), before)
            // A previously persisted sequence-bearing read, already immutable, must be
            // rewritten in place rather than deleted or acknowledged without a send.
            transaction.operationLogAddEntry(peerId: secret, tag: OperationLogTags.SecretOutgoing, tagLocalIndex: .automatic, tagMergedIndex: .automatic, contents: SecretChatOutgoingOperation(contents: .readMessagesContent(layer: .layer144, actionGloballyUniqueId: 55, globallyUniqueIds: [77]), mutable: false, delivered: false))
        }
        let original = try XCTUnwrap(self.operationEntries(OperationLogTags.SecretOutgoing).first)
        let taken = try XCTUnwrap(self.fixture.wait(takenImmutableSecretChatOutgoingOperation(postbox: self.fixture.postbox, peerId: secret, tagLocalIndex: original.tagLocalIndex)) ?? nil)
        XCTAssertEqual(taken.tagLocalIndex, original.tagLocalIndex)
        guard let operation = taken.contents as? SecretChatOutgoingOperation, case let .noop(layer, randomId) = operation.contents else { return XCTFail("read was not replaced by a real protocol noop") }
        XCTAssertEqual(layer, .layer144)
        XCTAssertEqual(randomId, 55)
        XCTAssertFalse(operation.delivered)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = false }
        let persisted = try XCTUnwrap(self.operationEntries(OperationLogTags.SecretOutgoing).first?.contents as? SecretChatOutgoingOperation)
        guard case .noop = persisted.contents else { return XCTFail("disabling ghost restored a deferred read") }
    }

    func testLegacyUnsequencedSecretReadCanBeRemovedWithoutAnEncryptedSend() throws {
        let secret = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(991003003))
        self.fixture.transaction { transaction in
            transaction.operationLogAddEntry(peerId: secret, tag: OperationLogTags.SecretOutgoing, tagLocalIndex: .automatic, tagMergedIndex: .automatic, contents: SecretChatOutgoingOperation(contents: .readMessagesContent(layer: .layer8, actionGloballyUniqueId: 55, globallyUniqueIds: [77]), mutable: true, delivered: false))
        }
        let original = try XCTUnwrap(self.operationEntries(OperationLogTags.SecretOutgoing).first)
        GhostModeSettings.shared.update(accountPeerId: self.account) { $0.dontReadMessages = true }
        XCTAssertNil(self.fixture.wait(takenImmutableSecretChatOutgoingOperation(postbox: self.fixture.postbox, peerId: secret, tagLocalIndex: original.tagLocalIndex)) ?? nil)
        XCTAssertTrue(self.operationEntries(OperationLogTags.SecretOutgoing).isEmpty)
        XCTAssertEqual(self.server.requestNames, [])
    }
}
