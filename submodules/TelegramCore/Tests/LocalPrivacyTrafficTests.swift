import Foundation
import XCTest
import Postbox
import SwiftSignalKit
import TelegramApi
import MtProtoKit
@testable import TelegramCore

final class LocalPrivacyTrafficTests: XCTestCase {
    private var fixture: StateSyncFixture!
    private var server: ScriptedServer!
    private var network: Network!
    private var account: Account?
    private var originalPreferences: LocalPrivacyPreferences!
    private let accountId = StateSyncFixture.accountPeerId
    private let peerId = StateSyncFixture.userPeerId(1001)

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.fixture = try StateSyncFixture(name: "local-privacy-traffic")
        self.originalPreferences = LocalPrivacySettings.shared.current(accountPeerId: self.accountId)
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0 = LocalPrivacyPreferences() }
        // Sending and replaying its server confirmation require an initialized account,
        // not the pre-bootstrap nil state used by synchronization startup tests.
        self.fixture.seedAccount(state: AuthorizedAccountState.State(pts: 100, qts: 0, date: Int32(Date().timeIntervalSince1970), seq: 0))
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: self.peerId, accessHash: 42, firstName: "Recipient")])
        self.server = ScriptedServer()
        self.network = Network.makeForTesting(engine: self.server, basePath: self.fixture.basePath + "/network", encryptionProvider: UnusedEncryptionProvider())
        self.network.shouldKeepConnection.set(.single(true))
    }

    override func tearDown() {
        // Also cancel an intentionally held send when an earlier assertion throws. Dropping
        // ScriptedServer's held array alone does not dispose the sender's subscriber chain.
        self.account?.pendingMessageManager.updatePendingMessageIds([])
        if let account = self.account {
            self.server.flush()
            // Replaying a send confirmation can start a state poll. Finish its real
            // operation queue before releasing the account and its Postbox.
            XCTAssertEqual(self.fixture.wait(account.stateManager.addCustomOperation(Signal<Bool, NoError>.single(true)), timeout: 2), true)
        }
        self.account = nil
        Account.sharedQueue.sync {}
        self.server?.flush()
        let held = self.server?.heldNames ?? []
        self.server?.dropHeld()
        self.network = nil
        self.server = nil
        if let fixture = self.fixture {
            let _ = fixture.wait(fixture.accountManager.transaction { _ in true }, timeout: 1)
            XCTAssertTrue(fixture.close(), "Postbox retained after Account disposal; held requests: \(held)")
        }
        self.fixture = nil
        if let original = self.originalPreferences {
            LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0 = original }
        }
        super.tearDown()
    }

    private func contactSnapshot(_ rows: [(Int64, Bool)]) -> Api.contacts.Contacts {
        let contacts: [Api.Contact] = rows.map { id, mutual in
            .contact(.init(userId: id, mutual: mutual ? .boolTrue : .boolFalse))
        }
        return .contacts(.init(contacts: contacts, savedCount: Int32(rows.count), users: rows.map { StateSyncApi.user(id: $0.0) }))
    }

    func testOneContactRefreshUpdatesBothDirectionsInAnOpenListWithoutOpeningChats() throws {
        let second = StateSyncFixture.userPeerId(1002)
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: second, accessHash: 43, firstName: "Second").withUpdatedFlags([.mutualContact, .isPremium])])
        self.fixture.transaction { $0.replaceContactPeerIds([self.peerId, second]) }
        let engine = TelegramEngine(account: self.makeAccount())
        let flags = self.fixture.observe(engine.data.subscribe(TelegramEngine.EngineData.Item.Contacts.List(includePresences: true))
        |> map { list -> [PeerId: Bool] in
            var result: [PeerId: Bool] = [:]
            for case let .user(user) in list.peers { result[user.id] = user.flags.contains(.mutualContact) }
            return result
        })
        flags.wait { $0.last == [self.peerId: false, second: true] }
        let method = "contacts.getContacts"
        self.server.on(method, .hold)
        engine.contacts.refreshContactRelationships()
        XCTAssertTrue(self.server.waitForRequest(method))
        engine.contacts.refreshContactRelationships()
        XCTAssertTrue(self.server.release(method, with: .result(self.contactSnapshot([(1002, false), (1001, true)]))))
        flags.wait { $0.last == [self.peerId: true, second: false] }
        let updated = try XCTUnwrap(self.fixture.peer(second) as? TelegramUser)
        XCTAssertEqual(updated.firstName, "Second")
        XCTAssertTrue(updated.flags.contains(.isPremium))
        engine.contacts.refreshContactRelationships()
        XCTAssertFalse(self.server.waitForRequest(method, count: 2, timeout: 0.1))
        XCTAssertEqual(self.server.requests.filter { $0.name == method }.map(\.payload), [Api.functions.contacts.getContacts(hash: 0).1.makeData()])
        XCTAssertFalse(self.server.requestNames.contains("users.getUsers"))
        XCTAssertFalse(self.server.requestNames.contains("users.getFullUser"))
    }

    func testContactSyncHydratesUnresolvedIdsAndPreservesEditsDuringRequest() throws {
        let absent = StateSyncFixture.userPeerId(1002)
        let added = StateSyncFixture.userPeerId(1003)
        let remote = StateSyncFixture.userPeerId(1004)
        self.fixture.seedPeers([StateSyncFixture.makeUser(id: added, accessHash: 44, firstName: "Added")])
        self.fixture.transaction { $0.replaceContactPeerIds([self.peerId, absent]) }
        self.server.on("contacts.getContacts", .hold)
        let completed = expectation(description: "contact sync")
        let request = syncContactsOnce(network: self.network, postbox: self.fixture.postbox, accountPeerId: self.accountId).start(completed: { completed.fulfill() })
        defer { request.dispose() }
        XCTAssertTrue(self.server.waitForRequest("contacts.getContacts"))
        self.fixture.transaction { $0.replaceContactPeerIds([added, absent]) }
        XCTAssertTrue(self.server.release("contacts.getContacts", with: .result(self.contactSnapshot([(1001, true), (1002, true), (1004, false)]))))
        wait(for: [completed], timeout: 5)
        XCTAssertEqual(self.fixture.transaction { $0.getContactPeerIds() }, Set([absent, added, remote]))
        XCTAssertTrue(try XCTUnwrap(self.fixture.peer(absent) as? TelegramUser).flags.contains(.mutualContact))
        XCTAssertFalse(try XCTUnwrap(self.fixture.peer(remote) as? TelegramUser).flags.contains(.mutualContact))
        XCTAssertEqual((self.fixture.peer(added) as? TelegramUser)?.firstName, "Added")
    }

    func testInitialContactBatchSurvivesMinUsersNotModifiedAndNetworkFailure() throws {
        let method = "contacts.getContacts"
        self.server.on(method, .result(self.contactSnapshot([(1001, true), (1002, false)])))
        self.server.on(method, .result(Api.contacts.Contacts.contactsNotModified))
        self.server.on(method, .error(code: 420, text: "FLOOD_WAIT_60"))
        for _ in 0 ..< 3 {
            _ = self.fixture.wait(syncContactsOnce(network: self.network, postbox: self.fixture.postbox, accountPeerId: self.accountId))
            XCTAssertEqual(self.fixture.transaction { $0.getContactPeerIds() }, Set([self.peerId, StateSyncFixture.userPeerId(1002)]))
            XCTAssertTrue(try XCTUnwrap(self.fixture.peer(self.peerId) as? TelegramUser).flags.contains(.mutualContact))
        }
        let minimal = Api.User.user(.init(flags: 1 << 20, flags2: 0, id: 1001, accessHash: nil, firstName: nil, lastName: nil, username: nil, phone: nil, photo: nil, status: nil, botInfoVersion: nil, restrictionReason: nil, botInlinePlaceholder: nil, langCode: nil, emojiStatus: nil, usernames: nil, storiesMaxId: nil, color: nil, profileColor: nil, botActiveUsers: nil, botVerificationIcon: nil, sendPaidMessagesStars: nil, linkedCommunityId: nil))
        self.fixture.transaction { updatePeers(transaction: $0, accountPeerId: self.accountId, peers: AccumulatedPeers(users: [minimal])) }
        XCTAssertTrue(try XCTUnwrap(self.fixture.peer(self.peerId) as? TelegramUser).flags.contains(.mutualContact))
        self.fixture.transaction { updatePeers(transaction: $0, accountPeerId: self.accountId, peers: AccumulatedPeers(users: [StateSyncApi.user(id: 1001)])) }
        XCTAssertFalse(try XCTUnwrap(self.fixture.peer(self.peerId) as? TelegramUser).flags.contains(.mutualContact))
    }

    func testReceiptKindsCancelHeldRequestsWithoutReplayingOnDisable() throws {
        let cases: [(LocalPrivacyReceiptKind, WritableKeyPath<LocalPrivacyPreferences, Bool>, String, () -> Signal<Bool, MTRpcError>)] = [
            (.messages, \.suppressReadReceipts, "messages.readHistory", {
                self.network.request(Api.functions.messages.readHistory(peer: .inputPeerSelf, maxId: 12)) |> map { _ in true }
            }),
            (.typing, \.suppressTyping, "messages.setTyping", {
                self.network.request(Api.functions.messages.setTyping(flags: 0, peer: .inputPeerSelf, topMsgId: nil, action: .sendMessageTypingAction)) |> map { _ in true }
            }),
            (.stories, \.suppressStoryReads, "stories.readStories", {
                self.network.request(Api.functions.stories.readStories(peer: .inputPeerSelf, maxId: 12)) |> map { _ in true }
            })
        ]
        for (kind, keyPath, method, request) in cases {
            self.server.on(method, .hold)
            let completed = expectation(description: "suppressed \(method) completes locally")
            let values = SignalRecorder<Bool?>()
            let disposable = localPrivacyReadRequest(accountPeerId: self.accountId, kind: kind, request: request()).start(next: {
                values.record($0)
            }, error: { _ in XCTFail("suppression is not an RPC error") }, completed: { completed.fulfill() })
            XCTAssertTrue(self.server.waitForRequest(method, count: 1, timeout: 1))
            let index = try XCTUnwrap(self.server.requests.last?.index)
            let otherPreferences = LocalPrivacySettings.shared.current(accountPeerId: self.peerId)
            defer { LocalPrivacySettings.shared.update(accountPeerId: self.peerId) { $0 = otherPreferences } }
            LocalPrivacySettings.shared.update(accountPeerId: self.peerId) { $0[keyPath: keyPath] = true }
            XCTAssertEqual(self.server.heldNames, [method], "another account must not cancel this request")
            LocalPrivacySettings.shared.update(accountPeerId: self.peerId) { $0[keyPath: keyPath] = false }
            LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0[keyPath: keyPath] = true }
            wait(for: [completed], timeout: 1)
            self.server.flush()
            XCTAssertEqual(values.values.count, 1)
            XCTAssertNil(values.values[0])
            XCTAssertTrue(self.server.cancelled.contains(index))
            XCTAssertTrue(self.server.heldNames.isEmpty)
            LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0[keyPath: keyPath] = false }
            XCTAssertFalse(self.server.waitForRequest(method, count: 2, timeout: 0.05))
            disposable.dispose()
        }
    }

    func testSuppressedContentIsConsumedAndViewOnceExpiresWithoutDeferredReceipt() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.suppressReadReceipts = true }
        let id = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 21)
        let image = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.CloudImage, id: 1), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        self.store(id: id, attributes: [
            ConsumableContentMessageAttribute(consumed: false),
            ConsumablePersonalMentionMessageAttribute(consumed: false, pending: false),
            AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil)
        ], media: [image])
        let _ = self.fixture.wait(_internal_markMessageContentAsConsumedInteractively(postbox: self.fixture.postbox, accountPeerId: self.accountId, messageId: id), timeout: 1)
        let message = try XCTUnwrap(self.fixture.message(id))
        XCTAssertEqual(message.attributes.compactMap { $0 as? ConsumableContentMessageAttribute }.first?.consumed, true)
        let mention = try XCTUnwrap(message.attributes.compactMap { $0 as? ConsumablePersonalMentionMessageAttribute }.first)
        XCTAssertTrue(mention.consumed)
        XCTAssertFalse(mention.pending)
        XCTAssertFalse(message.tags.contains(.unseenPersonalMessage))
        XCTAssertTrue(message.media.first is TelegramMediaExpiredContent)
        XCTAssertNotNil(message.attributes.compactMap { $0 as? AutoclearTimeoutMessageAttribute }.first?.countdownBeginTime)
        XCTAssertEqual(self.contentOperationCount(), 0)

        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.suppressReadReceipts = false }
        let manager = self.fixture.makeStateManager(network: self.network)
        self.server.on("messages.readMessageContents", .result(Api.messages.AffectedMessages.affectedMessages(.init(pts: 1, ptsCount: 0))))
        let disposable = managedSynchronizeConsumeMessageContentOperations(postbox: self.fixture.postbox, network: self.network, stateManager: manager).start()
        defer { disposable.dispose() }
        XCTAssertFalse(self.server.waitForRequest("messages.readMessageContents", count: 1, timeout: 0.05))
        let nextId = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 22)
        self.store(id: nextId, attributes: [ConsumableContentMessageAttribute(consumed: false)])
        let _ = self.fixture.wait(_internal_markMessageContentAsConsumedInteractively(postbox: self.fixture.postbox, accountPeerId: self.accountId, messageId: nextId), timeout: 1)
        XCTAssertTrue(self.server.waitForRequest("messages.readMessageContents", count: 1, timeout: 1))
        XCTAssertEqual(self.server.requests.first?.payload, Api.functions.messages.readMessageContents(id: [22]).1.makeData())
        self.fixture.eventually(timeout: 1) { self.contentOperationCount() == 0 }
    }

    func testQueuedSecretReceiptsPreserveSequenceSlotsAndCannotReplayAfterDisablingProtection() throws {
        for layer: SecretChatLayer in [.layer8, .layer46, .layer73, .layer101, .layer144] {
            for mutable in [true, false] {
                LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.suppressReadReceipts = true }
                let secretPeerId = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(Int64(layer.rawValue) * 2 + (mutable ? 1 : 0)))
                let index = try XCTUnwrap(self.fixture.transaction { transaction -> Int32 in
                    let index = transaction.operationLogGetNextEntryLocalIndex(peerId: secretPeerId, tag: OperationLogTags.SecretOutgoing)
                    let operation = SecretChatOutgoingOperation(contents: .readMessagesContent(layer: layer, actionGloballyUniqueId: 123, globallyUniqueIds: [456]), mutable: mutable, delivered: false)
                    transaction.operationLogAddEntry(peerId: secretPeerId, tag: OperationLogTags.SecretOutgoing, tagLocalIndex: .automatic, tagMergedIndex: .automatic, contents: operation)
                    return index
                })
                let frozen = self.fixture.wait(takenImmutableOperation(postbox: self.fixture.postbox, accountPeerId: self.accountId, peerId: secretPeerId, tagLocalIndex: index), timeout: 1) ?? nil
                LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.suppressReadReceipts = false }
                let retried = self.fixture.wait(takenImmutableOperation(postbox: self.fixture.postbox, accountPeerId: self.accountId, peerId: secretPeerId, tagLocalIndex: index), timeout: 1) ?? nil
                if mutable && layer == .layer8 {
                    XCTAssertNil(frozen)
                    XCTAssertNil(retried)
                    let count = self.fixture.transaction { transaction -> Int in
                        var count = 0
                        transaction.operationLogEnumerateEntries(peerId: secretPeerId, tag: OperationLogTags.SecretOutgoing) { _ in
                            count += 1
                            return true
                        }
                        return count
                    }
                    XCTAssertEqual(count, 0)
                } else {
                    let entry = try XCTUnwrap(frozen)
                    let retry = try XCTUnwrap(retried)
                    XCTAssertEqual(entry.tagLocalIndex, index)
                    XCTAssertEqual(retry.tagLocalIndex, index)
                    XCTAssertEqual(entry.mergedIndex, retry.mergedIndex)
                    for stored in [entry, retry] {
                        let operation = try XCTUnwrap(stored.contents as? SecretChatOutgoingOperation)
                        XCTAssertFalse(operation.mutable)
                        XCTAssertFalse(operation.delivered)
                        if mutable {
                            guard case let .noop(storedLayer, uniqueId) = operation.contents else {
                                XCTFail("A protected receipt must remain a protocol noop, including after disabling protection")
                                continue
                            }
                            XCTAssertEqual(storedLayer.rawValue, layer.rawValue)
                            XCTAssertEqual(uniqueId, 123)
                        } else {
                            guard case let .readMessagesContent(storedLayer, uniqueId, messageIds) = operation.contents else {
                                XCTFail("Already frozen encrypted operations must not change on retry")
                                continue
                            }
                            XCTAssertEqual(storedLayer, layer)
                            XCTAssertEqual(uniqueId, 123)
                            XCTAssertEqual(messageIds, [456])
                        }
                    }
                }
            }
        }
    }

    func testDelayedScheduleSurvivesStorageAndRebasesAfterUploadWithoutChangingManualDates() throws {
        let id = MessageId(peerId: self.peerId, namespace: Namespaces.Message.ScheduledLocal, id: 31)
        self.store(id: id, attributes: localPrivacyScheduledAttributes([], enabled: true, timestamp: 100, delay: 15))
        let persisted = try XCTUnwrap(self.fixture.message(id))
        XCTAssertEqual(localPrivacyAutomaticSchedule(persisted.attributes)?.automaticDelay, 15)
        self.fixture.transaction { transaction -> Void in
            let updated = rebaseLocalPrivacySchedule(transaction: transaction, message: persisted, timestamp: 400)
            XCTAssertEqual(updated.scheduleTime, 415)
            XCTAssertEqual(updated.timestamp, 415)
        }
        let rebased = try XCTUnwrap(self.fixture.message(id))
        XCTAssertEqual(rebased.scheduleTime, 415)
        XCTAssertEqual(rebased.timestamp, 415)
        let manual = try XCTUnwrap(localPrivacyAutomaticSchedule(rebased.attributes)).withUpdatedScheduleTime(scheduleWhenOnlineTimestamp)
        XCTAssertNil(manual.automaticDelay)
        let attributes = localPrivacyScheduledAttributes([manual], enabled: true, timestamp: 500, delay: 10)
        XCTAssertEqual(attributes.count, 1)
        XCTAssertEqual(localPrivacyRequestScheduleTime(manual, timestamp: 500), scheduleWhenOnlineTimestamp)
        for delay in [Int32(10), Int32(20)] {
            let automatic = try XCTUnwrap(localPrivacyAutomaticSchedule(localPrivacyScheduledAttributes([], enabled: true, timestamp: 500, delay: delay)))
            XCTAssertEqual(localPrivacyRequestScheduleTime(automatic, timestamp: 900), 900 + delay)
        }
    }

    func testAutomaticSendReachesTheServerAsAScheduledMessage() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let account = self.makeAccount()
        self.server.on("messages.sendMessage", .hold)
        let before = self.network.getApproximateRemoteTimestamp()
        let id = try self.enqueueText(account: account, attributes: [])
        XCTAssertEqual(id.namespace, Namespaces.Message.ScheduledLocal)
        XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", count: 1, timeout: 2))
        let message = try XCTUnwrap(self.fixture.message(id))
        let schedule = try XCTUnwrap(localPrivacyAutomaticSchedule(message.attributes))
        XCTAssertTrue((10 ... 20).contains(try XCTUnwrap(schedule.automaticDelay)))
        XCTAssertGreaterThanOrEqual(schedule.scheduleTime, before + 10)
        XCTAssertLessThanOrEqual(schedule.scheduleTime, self.network.getApproximateRemoteTimestamp() + 20)
        try self.assertTextRequest(message, scheduleTime: schedule.scheduleTime)
        try self.acknowledgeScheduledMessage(message, scheduleTime: schedule.scheduleTime)
    }

    func testSendNowReachesTheServerImmediatelyAndTheNextSendIsStillDelayed() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) {
            $0.scheduleMessages = true
            $0.suppressReadReceipts = true
        }
        let preferences = LocalPrivacySettings.shared.current(accountPeerId: self.accountId)
        let account = self.makeAccount()
        self.server.always("messages.sendMessage") { _ in .hold }

        let immediateId = try self.enqueueText(account: account, attributes: [], scheduleMode: .sendNow)
        XCTAssertEqual(immediateId.namespace, Namespaces.Message.Local)
        XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", count: 1, timeout: 2))
        let immediate = try XCTUnwrap(self.fixture.message(immediateId))
        XCTAssertNil(immediate.scheduleTime)
        try self.assertTextRequest(immediate, scheduleTime: nil)
        XCTAssertEqual(LocalPrivacySettings.shared.current(accountPeerId: self.accountId), preferences)

        let serverId = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 501)
        XCTAssertTrue(self.server.release("messages.sendMessage", with: .result(StateSyncApi.updateShortSentMessage(id: serverId.id, pts: 101, date: self.network.getApproximateRemoteTimestamp()))))
        self.fixture.eventually(timeout: 2) { self.fixture.message(serverId) != nil }
        let accepted = try XCTUnwrap(self.fixture.message(serverId))
        XCTAssertEqual(accepted.text, immediate.text)
        XCTAssertFalse(accepted.flags.contains(.Unsent))
        XCTAssertFalse(accepted.flags.contains(.Failed))
        XCTAssertNil(self.fixture.message(immediateId))

        let delayedId = try self.enqueueText(account: account, attributes: [])
        XCTAssertEqual(delayedId.namespace, Namespaces.Message.ScheduledLocal)
        XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", count: 2, timeout: 2))
        let delayed = try XCTUnwrap(self.fixture.message(delayedId))
        let schedule = try XCTUnwrap(localPrivacyAutomaticSchedule(delayed.attributes))
        XCTAssertTrue((10 ... 20).contains(try XCTUnwrap(schedule.automaticDelay)))
        try self.assertTextRequest(delayed, scheduleTime: schedule.scheduleTime, requestIndex: 1)
        try self.acknowledgeScheduledMessage(delayed, scheduleTime: schedule.scheduleTime)
        XCTAssertEqual(LocalPrivacySettings.shared.current(accountPeerId: self.accountId), preferences)
    }

    func testSendNowCoversTheWholeRichTextAndForwardBatchAndRetainsPaidAuthorization() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) {
            $0.scheduleMessages = true
            $0.suppressReadReceipts = true
        }
        let preferences = LocalPrivacySettings.shared.current(accountPeerId: self.accountId)
        let sourceId = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Cloud, id: 43)
        self.store(id: sourceId, attributes: [])
        let account = self.makeAccount()
        self.server.always("messages.sendMessage") { _ in .hold }
        self.server.always("messages.forwardMessages") { _ in .hold }
        let richText = RichTextMessageAttribute(instantPage: InstantPage(blocks: [.header(.plain("Rich send")), .paragraph(.bold(.plain("Keep formatting")))], media: [:], isComplete: true, rtl: false, url: "", views: nil), fullInstantPage: nil)
        let messages: [EnqueueMessage] = [
            .message(text: "Paid send", attributes: [PaidStarsMessageAttribute(stars: StarsAmount(value: 3, nanos: 0), postponeSending: false)], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: 81, bubbleUpEmojiOrStickersets: []),
            .message(text: "", attributes: [richText], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: 82, bubbleUpEmojiOrStickersets: []),
            .forward(source: sourceId, threadId: nil, grouping: .auto, attributes: [], correlationId: 83)
        ]
        let ids = try XCTUnwrap(self.fixture.wait(enqueueMessages(account: account, peerId: self.peerId, messages: messages, scheduleMode: .sendNow), timeout: 2))
        XCTAssertEqual(ids.compactMap { $0?.namespace }, Array(repeating: Namespaces.Message.Local, count: 3))
        let stored = try ids.map { try XCTUnwrap(self.fixture.message(try XCTUnwrap($0))) }
        XCTAssertEqual(stored.map { $0.attributes.compactMap { $0 as? OutgoingMessageInfoAttribute }.first?.correlationId }, [81, 82, 83])
        for message in stored {
            XCTAssertNil(message.scheduleTime)
            XCTAssertFalse(message.flags.contains(.Failed))
        }
        XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", count: 2, timeout: 2))
        XCTAssertTrue(self.server.waitForRequest("messages.forwardMessages", count: 1, timeout: 2))
        try self.assertTextRequest(stored[0], scheduleTime: nil, requestIndex: 0)
        try self.assertTextRequest(stored[1], scheduleTime: nil, requestIndex: 1)
        XCTAssertEqual(stored[1].attributes.compactMap { $0 as? RichTextMessageAttribute }.first, richText)
        let forwardedUniqueId = try XCTUnwrap(stored[2].attributes.compactMap { $0 as? OutgoingMessageInfoAttribute }.first?.uniqueId)
        let inputPeer = Api.InputPeer.inputPeerUser(.init(userId: self.peerId.id._internalGetInt64Value(), accessHash: 42))
        let request = Api.functions.messages.forwardMessages(flags: 0, fromPeer: inputPeer, id: [sourceId.id], randomId: [forwardedUniqueId], toPeer: inputPeer, topMsgId: nil, replyTo: nil, scheduleDate: nil, scheduleRepeatPeriod: nil, sendAs: nil, quickReplyShortcut: nil, effect: nil, videoTimestamp: nil, allowPaidStars: nil, suggestedPost: nil)
        XCTAssertEqual(self.server.requests.filter { $0.name == "messages.forwardMessages" }.map(\.payload), [request.1.makeData()])
        XCTAssertEqual(LocalPrivacySettings.shared.current(accountPeerId: self.accountId), preferences)
    }

    func testSendNowDoesNotRemoveManualDatesOrRepeatPeriods() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let account = self.makeAccount()
        self.server.always("messages.sendMessage") { _ in .hold }
        let dates = [self.network.getApproximateRemoteTimestamp() + 3600, scheduleWhenOnlineTimestamp]
        for (index, date) in dates.enumerated() {
            let repeatPeriod: Int32? = index == 0 ? 86400 : nil
            let id = try self.enqueueText(account: account, attributes: [OutgoingScheduleInfoMessageAttribute(scheduleTime: date, repeatPeriod: repeatPeriod)], scheduleMode: .sendNow)
            XCTAssertEqual(id.namespace, Namespaces.Message.ScheduledLocal)
            XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", count: index + 1, timeout: 2))
            let stored = try XCTUnwrap(self.fixture.message(id))
            XCTAssertNil(localPrivacyAutomaticSchedule(stored.attributes))
            XCTAssertEqual(stored.scheduleTime, date)
            XCTAssertEqual(stored.attributes.compactMap { $0 as? OutgoingScheduleInfoMessageAttribute }.first?.repeatPeriod, repeatPeriod)
            try self.assertTextRequest(stored, scheduleTime: date, requestIndex: index)
        }
    }

    func testSilentSendStillUsesAutomaticScheduling() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let account = self.makeAccount()
        self.server.on("messages.sendMessage", .hold)
        let id = try self.enqueueText(account: account, attributes: [NotificationInfoMessageAttribute(flags: .muted)])
        XCTAssertEqual(id.namespace, Namespaces.Message.ScheduledLocal)
        XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", timeout: 2))
        let stored = try XCTUnwrap(self.fixture.message(id))
        let schedule = try XCTUnwrap(localPrivacyAutomaticSchedule(stored.attributes))
        try self.assertTextRequest(stored, scheduleTime: schedule.scheduleTime)
    }

    func testManualSendDateIsNotReplacedByTheAutomaticDelay() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let account = self.makeAccount()
        self.server.on("messages.sendMessage", .hold)
        let date = self.network.getApproximateRemoteTimestamp() + 3600
        let id = try self.enqueueText(account: account, attributes: [OutgoingScheduleInfoMessageAttribute(scheduleTime: date, repeatPeriod: nil)])
        XCTAssertTrue(self.server.waitForRequest("messages.sendMessage", count: 1, timeout: 2))
        let message = try XCTUnwrap(self.fixture.message(id))
        XCTAssertNil(localPrivacyAutomaticSchedule(message.attributes))
        XCTAssertEqual(message.scheduleTime, date)
        try self.assertTextRequest(message, scheduleTime: date)
        try self.acknowledgeScheduledMessage(message, scheduleTime: date)
    }

    func testUnsupportedBotSendFailsLocallyInsteadOfSendingImmediately() throws {
        let bot = TelegramUser(id: self.peerId, accessHash: .personal(42), firstName: "Bot", lastName: nil, username: nil, phone: nil, photo: [], botInfo: BotUserInfo(flags: [], inlinePlaceholder: nil), restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        self.fixture.seedPeers([bot])
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let id = try self.enqueueText(account: self.makeAccount(), attributes: [])
        let message = try XCTUnwrap(self.fixture.message(id))
        XCTAssertEqual(id.namespace, Namespaces.Message.Local)
        XCTAssertTrue(message.flags.contains(.Failed))
        XCTAssertFalse(message.flags.contains(.Unsent))
        XCTAssertNil(message.scheduleTime)
        XCTAssertFalse(self.server.waitForRequest("messages.sendMessage", count: 1, timeout: 0.1))
    }

    func testInlineResultReturnsAcceptedScheduledIdBeforeNetworkAcknowledgement() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let account = self.makeAccount()
        self.server.on("messages.sendInlineBotResult", .hold)
        let result = self.inlineWidgetResult(caption: "Inline draft")
        let ids = try XCTUnwrap(self.fixture.wait(TelegramEngine(account: account).messages.enqueueOutgoingMessageWithChatContextResult(to: self.peerId, threadId: nil, botId: self.accountId, result: result, sendPaidMessageStars: nil, correlationId: 73), timeout: 2))
        let id = try XCTUnwrap(ids.first ?? nil)
        XCTAssertEqual(id.namespace, Namespaces.Message.ScheduledLocal)
        let stored = try XCTUnwrap(self.fixture.message(id))
        XCTAssertEqual(stored.text, "Inline draft")
        XCTAssertTrue(stored.flags.contains(.Unsent))
        XCTAssertEqual(stored.attributes.compactMap { $0 as? OutgoingMessageInfoAttribute }.first?.correlationId, 73)
        XCTAssertNotNil(localPrivacyAutomaticSchedule(stored.attributes))
        let scheduled = try XCTUnwrap(self.fixture.wait(account.viewTracker.scheduledMessagesViewForLocation(.peer(peerId: self.peerId, threadId: nil)) |> take(1), timeout: 2))
        XCTAssertTrue(scheduled.0.entries.contains(where: { $0.message.id == id }))
    }

    func testUnsupportedInlineWidgetReturnsNoAcceptedIds() throws {
        let account = self.makeAccount()
        let secretPeerId = PeerId(namespace: Namespaces.Peer.SecretChat, id: PeerId.Id._internalFromInt64Value(17))
        let ids = try XCTUnwrap(self.fixture.wait(TelegramEngine(account: account).messages.enqueueOutgoingMessageWithChatContextResult(to: secretPeerId, threadId: nil, botId: self.accountId, result: self.inlineWidgetResult(caption: ""), sendPaidMessageStars: nil, correlationId: 74), timeout: 2))
        XCTAssertTrue(ids.isEmpty)
    }

    func testInlineResultWithMissingDestinationReturnsNoAcceptedIds() throws {
        let account = self.makeAccount()
        let missingPeerId = StateSyncFixture.userPeerId(98765)
        let ids = try XCTUnwrap(self.fixture.wait(TelegramEngine(account: account).messages.enqueueOutgoingMessageWithChatContextResult(to: missingPeerId, threadId: nil, botId: self.accountId, result: self.inlineWidgetResult(caption: "Keep this draft"), sendPaidMessageStars: nil, correlationId: 75), timeout: 2))
        XCTAssertTrue(ids.compactMap { $0 }.isEmpty)
    }

    func testForwardCopiedFromLocalMessageRetainsSendCorrelation() throws {
        LocalPrivacySettings.shared.update(accountPeerId: self.accountId) { $0.scheduleMessages = true }
        let sourceId = MessageId(peerId: self.peerId, namespace: Namespaces.Message.Local, id: 43)
        self.store(id: sourceId, attributes: [])
        let account = self.makeAccount()
        self.server.on("messages.sendMessage", .hold)
        let ids = try XCTUnwrap(self.fixture.wait(enqueueMessages(account: account, peerId: self.peerId, messages: [.forward(source: sourceId, threadId: nil, grouping: .auto, attributes: [], correlationId: 76)]), timeout: 2))
        let id = try XCTUnwrap(ids.first ?? nil)
        let stored = try XCTUnwrap(self.fixture.message(id))
        XCTAssertEqual(id.namespace, Namespaces.Message.ScheduledLocal)
        XCTAssertEqual(stored.text, "Privacy regression")
        XCTAssertEqual(stored.attributes.compactMap { $0 as? OutgoingMessageInfoAttribute }.first?.correlationId, 76)
    }

    private func inlineWidgetResult(caption: String) -> ChatContextResult {
        let media = TelegramMediaWidget(width: 300, height: 0, payload: Data([1, 2, 3]), chatData: Data(), publicData: Data(), publicDataHash: 0, widgetId: 42)
        return .externalReference(ChatContextResult.ExternalReference(queryId: 1, id: "completion", type: "widget", title: nil, description: nil, url: nil, content: nil, thumbnail: nil, message: .widget(media: media, caption: caption, entities: nil, replyMarkup: nil)))
    }

    private func makeAccount() -> Account {
        // The account may poll after applying a send confirmation. An unanswered poll
        // retains its subscriber/Postbox even when the scripted server drops its entry.
        self.server.always("updates.getDifference") { _ in
            return .result(StateSyncApi.differenceEmpty(date: Int32(Date().timeIntervalSince1970), seq: 0))
        }
        self.server.always("account.updateDeviceLocked") { _ in .result(Api.Bool.boolTrue) }
        let arguments = NetworkInitializationArguments(apiId: 1, apiHash: "privacy-test", languagesCategory: "ios", appVersion: "test", voipMaxLayer: 0, voipVersions: [], appData: .single(nil), externalRequestVerificationStream: .never(), externalRecaptchaRequestVerification: { _, _ in .never() }, autolockDeadine: .single(nil), encryptionProvider: UnusedEncryptionProvider(), deviceModelName: nil, useBetaFeatures: false, isICloudEnabled: false)
        let account = Account(accountManager: self.fixture.accountManager, id: AccountRecordId(rawValue: 1), basePath: self.fixture.basePath, testingEnvironment: false, postbox: self.fixture.postbox, network: self.network, networkArguments: arguments, peerId: self.accountId, auxiliaryMethods: StateSyncFixture.makeAuxiliaryMethods(), supplementary: true, isSupportUser: false)
        self.account = account
        self.network.shouldKeepConnection.set(.single(true))
        return account
    }

    private func enqueueText(account: Account, attributes: [MessageAttribute], scheduleMode: EnqueueMessageScheduleMode = .standard) throws -> MessageId {
        let message = EnqueueMessage.message(text: "Delayed message", attributes: attributes, inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        let ids = try XCTUnwrap(self.fixture.wait(enqueueMessages(account: account, peerId: self.peerId, messages: [message], scheduleMode: scheduleMode), timeout: 2))
        return try XCTUnwrap(ids.first ?? nil)
    }

    private func assertTextRequest(_ message: Message, scheduleTime: Int32?, requestIndex: Int? = nil) throws {
        let uniqueId = try XCTUnwrap(message.attributes.compactMap { $0 as? OutgoingMessageInfoAttribute }.first?.uniqueId)
        let repeatPeriod = message.attributes.compactMap { $0 as? OutgoingScheduleInfoMessageAttribute }.first?.repeatPeriod
        let richMessage = message.attributes.compactMap { $0 as? RichTextMessageAttribute }.first?.apiInputRichMessage(users: [])
        let paidStars = message.attributes.compactMap { $0 as? PaidStarsMessageAttribute }.first?.stars.value
        let isSilent = message.attributes.compactMap { $0 as? NotificationInfoMessageAttribute }.contains(where: { $0.flags.contains(.muted) })
        var flags: Int32 = 1 << 7
        if scheduleTime != nil { flags |= 1 << 10 }
        if repeatPeriod != nil { flags |= 1 << 24 }
        if richMessage != nil { flags |= 1 << 23 }
        if paidStars != nil { flags |= 1 << 21 }
        if isSilent { flags |= 1 << 5 }
        let request = Api.functions.messages.sendMessage(flags: flags, peer: .inputPeerUser(.init(userId: self.peerId.id._internalGetInt64Value(), accessHash: 42)), replyTo: nil, message: message.text, randomId: uniqueId, replyMarkup: nil, entities: nil, scheduleDate: scheduleTime, scheduleRepeatPeriod: repeatPeriod, sendAs: nil, quickReplyShortcut: nil, effect: nil, allowPaidStars: paidStars, suggestedPost: nil, richMessage: richMessage)
        let requests = self.server.requests.filter { $0.name == "messages.sendMessage" }
        if let requestIndex {
            XCTAssertGreaterThan(requests.count, requestIndex)
            guard requests.indices.contains(requestIndex) else { return }
            XCTAssertEqual(requests[requestIndex].payload, request.1.makeData())
        } else {
            XCTAssertEqual(requests.map(\.payload), [request.1.makeData()])
        }
    }

    private func acknowledgeScheduledMessage(_ message: Message, scheduleTime: Int32) throws {
        let uniqueId = try XCTUnwrap(message.attributes.compactMap { $0 as? OutgoingMessageInfoAttribute }.first?.uniqueId)
        let serverId = MessageId(peerId: self.peerId, namespace: Namespaces.Message.ScheduledCloud, id: 501)
        let serverMessage = StateSyncApi.privateMessage(id: serverId.id, peerUserId: self.peerId.id._internalGetInt64Value(), fromUserId: self.accountId.id._internalGetInt64Value(), date: scheduleTime, text: message.text, outgoing: true)
        let updates = StateSyncApi.updates([
            .updateMessageID(.init(id: serverId.id, randomId: uniqueId)),
            .updateNewScheduledMessage(.init(message: serverMessage))
        ], date: self.network.getApproximateRemoteTimestamp(), seq: 0)
        XCTAssertTrue(self.server.release("messages.sendMessage", with: .result(updates)))
        self.fixture.eventually(timeout: 2) { self.fixture.message(serverId) != nil }
        let accepted = try XCTUnwrap(self.fixture.message(serverId))
        XCTAssertEqual(accepted.timestamp, scheduleTime)
        XCTAssertEqual(accepted.text, message.text)
        XCTAssertFalse(accepted.flags.contains(.Unsent))
        XCTAssertFalse(accepted.flags.contains(.Failed))
        XCTAssertNil(self.fixture.message(message.id))
    }

    private func store(id: MessageId, attributes: [MessageAttribute], media: [Media] = []) {
        self.fixture.transaction { transaction -> Void in
            let message = StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 100, flags: [.Incoming], tags: [.unseenPersonalMessage], globalTags: [], localTags: [], forwardInfo: nil, authorId: self.peerId, text: "Privacy regression", attributes: attributes, media: media)
            let _ = transaction.addMessages([message], location: .Random)
        }
    }

    private func contentOperationCount() -> Int {
        return self.fixture.transaction { transaction -> Int in
            var count = 0
            transaction.operationLogEnumerateEntries(peerId: self.peerId, tag: OperationLogTags.SynchronizeConsumeMessageContents) { _ in
                count += 1
                return true
            }
            return count
        } ?? -1
    }
}
