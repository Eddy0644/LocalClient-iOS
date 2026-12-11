import Foundation
import XCTest
import Postbox
import TelegramCore
import AccountContext
import ChatInterfaceState
@testable import TelegramUI

final class ChatSendCompletionTests: XCTestCase {
    private final class Panel {
        var isPresented = true
        var dismissals = 0

        func dismiss() {
            self.isPresented = false
            self.dismissals += 1
        }
    }

    private final class Composer {
        var state = ChatInterfaceState().withUpdatedComposeInputState(ChatTextInputState(inputText: NSAttributedString(string: "Submitted draft")))
        var persistedState = ChatInterfaceState()
        var inputVersion = 0
        var panel = Panel()

        func edit(_ transform: (ChatInterfaceState) -> ChatInterfaceState) {
            let updated = transform(self.state)
            if ChatSendCompletion.inputStateChanged(self.state, updated) {
                self.inputVersion += 1
            }
            self.state = updated
        }

        func send(correlationId: Int64) -> ChatSendCompletion {
            self.persistedState = self.state
            let sentVersion = self.inputVersion
            let panel = self.panel
            return ChatSendCompletion(correlationId: correlationId, completion: {
                let cleared = self.state.withUpdatedComposeInputState(ChatTextInputState()).withUpdatedReplyMessageSubject(nil).withUpdatedForwardMessageIds(nil).withUpdatedMediaDraftState(nil)
                self.state = ChatSendCompletion.preservingNewInput(sentVersion: sentVersion, currentVersion: self.inputVersion, current: self.state, updated: cleared)
                self.persistedState = self.state
                panel.dismiss()
            })
        }
    }

    private let peerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(42))

    private func id(_ namespace: Int32, _ value: Int32 = 1) -> EngineMessage.Id {
        return EngineMessage.Id(peerId: self.peerId, namespace: namespace, id: value)
    }

    func testOrdinarySendEnqueueBeforeHistory() {
        let composer = Composer()
        let completion = composer.send(correlationId: 10)
        completion.enqueued(messageIds: [self.id(Namespaces.Message.Local)], waitsForScheduledHistory: false)
        XCTAssertFalse(completion.isFinished)
        XCTAssertFalse(completion.historyUpdated(correlationIds: [99]))
        XCTAssertEqual(composer.state.composeInputState.inputText.string, "Submitted draft")
        XCTAssertTrue(composer.panel.isPresented)
        XCTAssertTrue(completion.historyUpdated(correlationIds: [10]))
        XCTAssertTrue(composer.state.composeInputState.isEmpty)
        XCTAssertNil(composer.persistedState.synchronizeableInputState)
        XCTAssertEqual(composer.panel.dismissals, 1)
    }

    func testOrdinarySendHistoryBeforeEnqueue() {
        let composer = Composer()
        let completion = composer.send(correlationId: 10)
        XCTAssertTrue(completion.historyUpdated(correlationIds: [10]))
        XCTAssertFalse(completion.isFinished)
        XCTAssertFalse(composer.state.composeInputState.isEmpty)
        completion.enqueued(messageIds: [self.id(Namespaces.Message.Local)], waitsForScheduledHistory: false)
        XCTAssertTrue(completion.isFinished)
        XCTAssertTrue(composer.state.composeInputState.isEmpty)
        XCTAssertNil(composer.persistedState.synchronizeableInputState)
        XCTAssertEqual(composer.panel.dismissals, 1)
    }

    func testScheduledLocalCompletesWithoutAnyHistoryAndDoesNotReplayOnNewDraft() throws {
        let composer = Composer()
        composer.state = composer.state.withUpdatedReplyMessageSubject(.init(messageId: self.id(Namespaces.Message.Cloud), quote: nil, innerSubject: nil)).withUpdatedForwardMessageIds([self.id(Namespaces.Message.Cloud, 2)])
        let completion = composer.send(correlationId: 10)
        completion.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        XCTAssertTrue(completion.isFinished)
        XCTAssertTrue(composer.state.composeInputState.isEmpty)
        XCTAssertNil(composer.state.replyMessageSubject)
        XCTAssertNil(composer.state.forwardMessageIds)
        XCTAssertNil(composer.persistedState.synchronizeableInputState)
        let persisted = try EngineDecoder.decode(ChatInterfaceState.self, from: EngineEncoder.encode(composer.persistedState))
        XCTAssertNil(persisted.synchronizeableInputState)

        let sentPanel = composer.panel
        composer.panel = Panel()
        composer.edit { $0.withUpdatedComposeInputState(ChatTextInputState(inputText: NSAttributedString(string: "New draft"))) }
        XCTAssertFalse(completion.historyUpdated(correlationIds: [99]))
        XCTAssertFalse(completion.historyUpdated(correlationIds: [10]))
        completion.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        XCTAssertEqual(composer.state.composeInputState.inputText.string, "New draft")
        XCTAssertEqual(sentPanel.dismissals, 1)
        XCTAssertTrue(composer.panel.isPresented)
    }

    func testNewDraftBeforeAcceptanceIsPreservedEvenWhenRetypedIdentically() {
        let composer = Composer()
        let completion = composer.send(correlationId: 10)
        let sentPanel = composer.panel
        composer.panel = Panel()
        composer.edit { $0.withUpdatedComposeInputState(ChatTextInputState()) }
        composer.edit { $0.withUpdatedComposeInputState(ChatTextInputState(inputText: NSAttributedString(string: "Submitted draft"))) }
        completion.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        XCTAssertEqual(composer.state.composeInputState.inputText.string, "Submitted draft")
        XCTAssertEqual(composer.persistedState.composeInputState.inputText.string, "Submitted draft")
        XCTAssertEqual(sentPanel.dismissals, 1)
        XCTAssertTrue(composer.panel.isPresented)
    }

    func testScheduledVoiceDraftClearsOnlyTheSubmittedRecording() {
        let composer = Composer()
        composer.state = composer.state.withUpdatedMediaDraftState(.video(.init(duration: 2, frames: [], framesUpdateTimestamp: 1, trimRange: nil)))
        let first = composer.send(correlationId: 10)
        first.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        XCTAssertNil(composer.state.mediaDraftState)
        XCTAssertFalse(composer.panel.isPresented)

        composer.edit { $0.withUpdatedMediaDraftState(.video(.init(duration: 3, frames: [], framesUpdateTimestamp: 2, trimRange: nil))) }
        composer.panel = Panel()
        let second = composer.send(correlationId: 20)
        let submittedPanel = composer.panel
        composer.edit { $0.withUpdatedMediaDraftState(.video(.init(duration: 4, frames: [], framesUpdateTimestamp: 3, trimRange: nil))) }
        let newRecording = composer.state.mediaDraftState
        composer.panel = Panel()
        second.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal, 2)], waitsForScheduledHistory: false)
        XCTAssertEqual(composer.state.mediaDraftState, newRecording)
        XCTAssertEqual(submittedPanel.dismissals, 1)
        XCTAssertTrue(composer.panel.isPresented)
    }

    func testEmptyAndRejectedEnqueuesLeaveDraftAndPanelIntact() {
        let results: [[EngineMessage.Id?]] = [[], [nil, nil]]
        for ids in results {
            let composer = Composer()
            let completion = composer.send(correlationId: 10)
            completion.enqueued(messageIds: ids, waitsForScheduledHistory: false)
            XCTAssertTrue(completion.isFinished)
            XCTAssertFalse(completion.isAccepted)
            XCTAssertFalse(completion.historyUpdated(correlationIds: [10]))
            XCTAssertFalse(composer.state.composeInputState.isEmpty)
            XCTAssertNotNil(composer.persistedState.synchronizeableInputState)
            XCTAssertTrue(composer.panel.isPresented)
            XCTAssertEqual(composer.panel.dismissals, 0)
        }
    }

    func testMatchingHistoryDoesNotTurnRejectedEnqueueIntoSuccess() {
        let composer = Composer()
        let completion = composer.send(correlationId: 10)
        completion.historyUpdated(correlationIds: [10])
        completion.enqueued(messageIds: [], waitsForScheduledHistory: false)
        XCTAssertFalse(completion.isAccepted)
        XCTAssertFalse(composer.state.composeInputState.isEmpty)
        XCTAssertTrue(composer.panel.isPresented)
    }

    func testManualScheduleUsesTheCurrentHistoryNamespace() {
        for namespace in [Namespaces.Message.ScheduledLocal, Namespaces.Message.ScheduledCloud] {
            let normalChat = Composer()
            let normalSend = normalChat.send(correlationId: 10)
            normalSend.enqueued(messageIds: [self.id(namespace)], waitsForScheduledHistory: false)
            XCTAssertTrue(normalChat.state.composeInputState.isEmpty)

            let scheduledChat = Composer()
            let scheduledSend = scheduledChat.send(correlationId: 20)
            scheduledSend.enqueued(messageIds: [self.id(namespace)], waitsForScheduledHistory: true)
            XCTAssertFalse(scheduledChat.state.composeInputState.isEmpty)
            scheduledSend.historyUpdated(correlationIds: [20])
            XCTAssertTrue(scheduledChat.state.composeInputState.isEmpty)
            XCTAssertEqual(scheduledChat.panel.dismissals, 1)
        }
    }

    func testOverlappingSendsCannotCompleteEachOthersDraftOrPanel() {
        let composer = Composer()
        let firstPanel = composer.panel
        let first = composer.send(correlationId: 10)
        composer.edit { $0.withUpdatedComposeInputState(ChatTextInputState(inputText: NSAttributedString(string: "Second send"))) }
        composer.panel = Panel()
        let secondPanel = composer.panel
        let second = composer.send(correlationId: 20)
        first.enqueued(messageIds: [self.id(Namespaces.Message.Local)], waitsForScheduledHistory: false)
        second.enqueued(messageIds: [self.id(Namespaces.Message.Local, 2)], waitsForScheduledHistory: false)

        first.historyUpdated(correlationIds: [10])
        XCTAssertFalse(second.historyUpdated(correlationIds: [10]))
        XCTAssertEqual(composer.state.composeInputState.inputText.string, "Second send")
        XCTAssertEqual(firstPanel.dismissals, 1)
        XCTAssertTrue(secondPanel.isPresented)
        second.historyUpdated(correlationIds: [20])
        XCTAssertTrue(composer.state.composeInputState.isEmpty)
        XCTAssertEqual(secondPanel.dismissals, 1)
        XCTAssertFalse(first.historyUpdated(correlationIds: [20]))
    }

    func testCompletionIsConsumedBeforeReentrantHistoryDelivery() {
        var completion: ChatSendCompletion!
        var dismissals = 0
        completion = ChatSendCompletion(correlationId: 10, completion: {
            dismissals += 1
            completion.historyUpdated(correlationIds: [10])
            completion.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        })
        completion.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        XCTAssertEqual(dismissals, 1)
    }

    func testPartialAndMixedBatchesUseAcceptedMessagesOnly() {
        let scheduled = Composer()
        let scheduledSend = scheduled.send(correlationId: 10)
        scheduledSend.enqueued(messageIds: [nil, self.id(Namespaces.Message.ScheduledLocal)], waitsForScheduledHistory: false)
        XCTAssertTrue(scheduled.state.composeInputState.isEmpty)

        let mixed = Composer()
        let mixedSend = mixed.send(correlationId: 20)
        mixedSend.enqueued(messageIds: [self.id(Namespaces.Message.ScheduledLocal), nil, self.id(Namespaces.Message.Local, 2)], waitsForScheduledHistory: false)
        XCTAssertFalse(mixed.state.composeInputState.isEmpty)
        mixedSend.historyUpdated(correlationIds: [20])
        XCTAssertTrue(mixed.state.composeInputState.isEmpty)
        XCTAssertEqual(mixed.panel.dismissals, 1)
    }

    func testQuickReplyTemplateWaitsForItsOwnInsertion() {
        let composer = Composer()
        let completion = composer.send(correlationId: 10)
        completion.awaitCustomHistory()
        XCTAssertFalse(completion.historyUpdated(correlationIds: [20]))
        XCTAssertFalse(composer.state.composeInputState.isEmpty)
        XCTAssertTrue(completion.historyUpdated(correlationIds: [10]))
        XCTAssertTrue(composer.state.composeInputState.isEmpty)
        XCTAssertFalse(completion.historyUpdated(correlationIds: [10]))
        XCTAssertEqual(composer.panel.dismissals, 1)
    }

    func testPreparationPreservesAnimationAndCorrelatesTextAndForwardBatches() {
        let composer = Composer()
        let completion = composer.send(correlationId: 10)
        let messages: [EnqueueMessage] = [
            .message(text: "Caption", attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: 30, bubbleUpEmojiOrStickersets: []),
            .forward(source: self.id(Namespaces.Message.Cloud), threadId: nil, grouping: .auto, attributes: [], correlationId: nil),
            .forward(source: self.id(Namespaces.Message.Cloud, 2), threadId: nil, grouping: .auto, attributes: [], correlationId: 40)
        ]
        let prepared = completion.prepare(messages: messages)
        XCTAssertEqual(prepared.count, messages.count)
        guard case let .message(text, _, _, _, _, _, _, _, textCorrelation, _) = prepared[0],
              case let .forward(firstSource, _, _, _, firstCorrelation) = prepared[1],
              case let .forward(secondSource, _, _, _, secondCorrelation) = prepared[2] else {
            return XCTFail("Message kinds changed")
        }
        XCTAssertEqual(text, "Caption")
        XCTAssertEqual(textCorrelation, 30)
        XCTAssertEqual(firstSource, self.id(Namespaces.Message.Cloud))
        XCTAssertEqual(firstCorrelation, 10)
        XCTAssertEqual(secondSource, self.id(Namespaces.Message.Cloud, 2))
        XCTAssertEqual(secondCorrelation, 40)
        XCTAssertEqual(completion.correlationIds, [10, 30, 40])
        completion.enqueued(messageIds: [nil, self.id(Namespaces.Message.Local), nil], waitsForScheduledHistory: false)
        completion.historyUpdated(correlationIds: [10])
        XCTAssertTrue(composer.state.composeInputState.isEmpty)
    }
}
