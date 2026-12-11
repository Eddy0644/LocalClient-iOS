import Foundation
import Postbox
import TelegramCore
import ChatInterfaceState

// One local enqueue, not a network acknowledgement. Both callbacks may arrive first.
final class ChatSendCompletion {
    let correlationId: Int64
    private(set) var correlationIds: Set<Int64>
    private(set) var isFinished = false
    private(set) var isAccepted = false
    private(set) var hasMatchingHistory = false
    private var acceptsOnHistory = false
    private var completion: (() -> Void)?

    init(correlationId: Int64, completion: @escaping () -> Void) {
        self.correlationId = correlationId
        self.correlationIds = [correlationId]
        self.completion = completion
    }

    func prepare(messages: [EnqueueMessage]) -> [EnqueueMessage] {
        var prepared = messages
        for index in messages.indices {
            let message = messages[index]
            let existingCorrelationId: Int64?
            switch message {
            case let .message(_, _, _, _, _, _, _, _, correlationId, _), let .forward(_, _, _, _, correlationId):
                existingCorrelationId = correlationId
            }
            if let existingCorrelationId {
                self.correlationIds.insert(existingCorrelationId)
            } else {
                prepared[index] = message.withUpdatedCorrelationId(self.correlationId)
            }
        }
        return prepared
    }

    func enqueued(messageIds: [EngineMessage.Id?], waitsForScheduledHistory: Bool) {
        guard !self.isFinished else {
            return
        }
        var hasAcceptedMessage = false
        var hasMessageInHistory = false
        for case let id? in messageIds {
            hasAcceptedMessage = true
            if waitsForScheduledHistory || !Namespaces.Message.allScheduled.contains(id.namespace) {
                hasMessageInHistory = true
            }
        }
        guard hasAcceptedMessage else {
            self.isFinished = true
            self.completion = nil
            return
        }
        self.isAccepted = true
        if !hasMessageInHistory || self.hasMatchingHistory {
            self.finish()
        }
    }

    // Custom quick-reply/welcome contents have no enqueue result. Their own correlated
    // local history insertion is the acceptance, never an unrelated view update.
    func awaitCustomHistory() {
        self.acceptsOnHistory = true
    }

    @discardableResult
    func historyUpdated(correlationIds: Set<Int64>) -> Bool {
        guard !self.isFinished, !self.correlationIds.isDisjoint(with: correlationIds) else {
            return false
        }
        self.hasMatchingHistory = true
        if self.acceptsOnHistory {
            self.isAccepted = true
        }
        if self.isAccepted {
            self.finish()
        }
        return true
    }

    private func finish() {
        self.isFinished = true
        let completion = self.completion
        self.completion = nil
        completion?()
    }

    static func inputStateChanged(_ lhs: ChatInterfaceState, _ rhs: ChatInterfaceState) -> Bool {
        if lhs === rhs {
            return false
        }
        return lhs.composeInputState != rhs.composeInputState
            || lhs.replyMessageSubject != rhs.replyMessageSubject
            || lhs.forwardMessageIds != rhs.forwardMessageIds
            || lhs.forwardOptionsState != rhs.forwardOptionsState
            || lhs.editMessage != rhs.editMessage
            || lhs.mediaDraftState != rhs.mediaDraftState
            || lhs.sendMessageEffect != rhs.sendMessageEffect
            || lhs.postSuggestionState != rhs.postSuggestionState
            || lhs.composeDisableUrlPreviews != rhs.composeDisableUrlPreviews
    }

    // A version, rather than text equality, also protects a new draft retyped identically.
    static func preservingNewInput(sentVersion: Int, currentVersion: Int, current: ChatInterfaceState, updated: ChatInterfaceState) -> ChatInterfaceState {
        return sentVersion == currentVersion ? updated : current
    }
}
