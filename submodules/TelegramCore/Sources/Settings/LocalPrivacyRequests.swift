import Postbox
import SwiftSignalKit
import MtProtoKit

enum LocalPrivacyReceiptKind {
    case messages
    case stories
    case typing

    func isSuppressed(by preferences: LocalPrivacyPreferences) -> Bool {
        switch self {
        case .messages: return preferences.suppressReadReceipts
        case .stories: return preferences.suppressStoryReads
        case .typing: return preferences.suppressTyping
        }
    }
}

/// nil means local-only, not a fabricated server acknowledgement. Callers still finish their
/// local bookkeeping, but must never apply a server pts/result when none was received.
/// Enabling protection cancels a pending request; completing locally prevents replay on disable.
func localPrivacyReadRequest<T>(accountPeerId: PeerId, kind: LocalPrivacyReceiptKind = .messages, settings: LocalPrivacySettings = .shared, request: @autoclosure @escaping () -> Signal<T, MTRpcError>) -> Signal<T?, MTRpcError> {
    return settings.signal(accountPeerId: accountPeerId)
    |> map { kind.isSuppressed(by: $0) }
    |> distinctUntilChanged
    |> castError(MTRpcError.self)
    |> mapToSignal { suppressed -> Signal<T?, MTRpcError> in
        if suppressed {
            return .single(nil)
        }
        return request() |> map(Optional.init)
    }
    |> take(1)
}

// Observe user activity, not keepalives, downloads or state synchronization. No request is
// modified here. The account's presence manager coalesces these events before going offline.
func localPrivacyActivityAffectsPresence(_ method: String) -> Bool {
    switch method {
    case "messages.sendMessage", "messages.sendMedia", "messages.sendMultiMedia",
         "messages.forwardMessages", "messages.sendInlineBotResult", "messages.sendScheduledMessages",
         "messages.sendQuickReplyMessages", "messages.editMessage", "ephemeral.sendMessage",
         "messages.sendEncrypted", "messages.sendEncryptedFile", "messages.sendEncryptedService",
         "messages.setTyping", "messages.setEncryptedTyping", "messages.readHistory",
         "channels.readHistory", "messages.readDiscussion", "messages.readSavedHistory",
         "messages.readEncryptedHistory", "messages.readMessageContents", "channels.readMessageContents",
         "messages.readReactions", "messages.readPollVotes", "messages.sendReaction", "messages.sendVote",
         "stories.readStories", "stories.incrementStoryViews", "stories.sendReaction":
        return true
    default:
        return false
    }
}
