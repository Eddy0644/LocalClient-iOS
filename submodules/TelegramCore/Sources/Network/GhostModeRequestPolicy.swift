import Foundation
import Postbox
import SwiftSignalKit
import MtProtoKit
internal import TelegramApi

enum GhostModeRequestKind {
    case messageRead
    case storyRead
    case typing
    case online
    case offline
    case activity
    case unrelated

    init(_ description: FunctionDescription) {
        switch description.name {
        case "messages.readHistory", "channels.readHistory", "messages.readDiscussion", "messages.readSavedHistory", "messages.readEncryptedHistory", "messages.readMessageContents", "channels.readMessageContents", "messages.readMentions", "messages.readReactions", "messages.readPollVotes":
            self = .messageRead
        case "stories.readStories", "stories.incrementStoryViews":
            self = .storyRead
        case "messages.getMessagesViews":
            if let increment = description.parameters.first(where: { $0.0 == "increment" })?.1.value as? Api.Bool, case .boolTrue = increment {
                self = .messageRead
            } else {
                self = .unrelated
            }
        case "messages.setTyping", "messages.setEncryptedTyping":
            // Includes recording/upload/game actions and text/rich-message live drafts.
            self = .typing
        case "account.updateStatus":
            if let offline = description.parameters.first(where: { $0.0 == "offline" })?.1.value as? Api.Bool, case .boolTrue = offline {
                self = .offline
            } else {
                self = .online
            }
        case "messages.sendMessage", "messages.sendMedia", "messages.sendMultiMedia", "messages.forwardMessages", "messages.sendInlineBotResult", "messages.sendEncrypted", "messages.sendEncryptedFile", "messages.sendEncryptedService", "messages.sendReaction", "stories.sendStory", "stories.sendReaction":
            self = .activity
        default:
            self = .unrelated
        }
    }

    func isSuppressed(by value: GhostModePreferences) -> Bool {
        switch self {
        case .messageRead: return value.dontReadMessages
        case .storyRead: return value.dontReadStories
        case .typing: return value.dontSendTyping
        case .online: return value.dontSendOnline
        case .offline, .activity, .unrelated: return false
        }
    }

    var mayMakeOnline: Bool {
        switch self {
        case .messageRead, .storyRead, .typing, .online, .activity: return true
        case .offline, .unrelated: return false
        }
    }
}

extension Network {
    /// A suppressed call completes with no result, never with fabricated Bool/PTS/Updates.
    /// Completion retires the owning operation; toggling off cannot replay the call. A
    /// live toggle also disposes a request that is still pending in the network engine.
    func ghostModeRequest<T>(kind: GhostModeRequestKind, signal: Signal<T, MTRpcError>) -> Signal<T, MTRpcError> {
        guard kind.mayMakeOnline else { return signal }
        if case .activity = kind {
            return Signal { subscriber in
                self.notifyGhostModeActivity()
                return signal.start(next: subscriber.putNext, error: subscriber.putError, completed: subscriber.putCompletion)
            }
        }
        let initiallySuppressed = kind.isSuppressed(by: self.ghostModePreferences)
        return Signal { subscriber in
            guard !initiallySuppressed, !kind.isSuppressed(by: self.ghostModePreferences) else {
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let requestDisposable = MetaDisposable()
            let policyDisposable = MetaDisposable()
            let completed = Atomic(value: false)
            let policy = self.ghostModeSettingsSignal.start(next: { value in
                if kind.isSuppressed(by: value) {
                    if !completed.swap(true) {
                        requestDisposable.dispose()
                        subscriber.putCompletion()
                    }
                }
            })
            policyDisposable.set(policy)
            if !completed.with({ $0 }) {
                self.notifyGhostModeActivity()
                // Do not hold the policy lock across engine.add or subscriber callbacks:
                // an engine may hand its response back before add has returned. A racing
                // toggle disposes this MetaDisposable even before its child is assigned.
                requestDisposable.set(signal.start(next: { value in
                    if !completed.with({ $0 }) { subscriber.putNext(value) }
                }, error: { error in
                    if !completed.swap(true) { subscriber.putError(error) }
                }, completed: {
                    if !completed.swap(true) { subscriber.putCompletion() }
                }))
            }
            return ActionDisposable {
                policyDisposable.dispose()
                requestDisposable.dispose()
            }
        }
    }
}
