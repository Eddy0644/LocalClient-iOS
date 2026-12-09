import Foundation
import Postbox

func localPrivacyScheduledAttributes(_ attributes: [MessageAttribute], enabled: Bool, timestamp: Int32, delay: Int32) -> [MessageAttribute] {
    guard enabled, !attributes.contains(where: { $0 is OutgoingScheduleInfoMessageAttribute || $0 is OutgoingQuickReplyMessageAttribute }) else {
        return attributes
    }
    let delay = max(10, min(20, delay))
    return attributes + [OutgoingScheduleInfoMessageAttribute(scheduleTime: Int32(clamping: Int64(timestamp) + Int64(delay)), repeatPeriod: nil, automaticDelay: delay)]
}

func localPrivacyAutomaticSchedule(_ attributes: [MessageAttribute]) -> OutgoingScheduleInfoMessageAttribute? {
    return attributes.first(where: { ($0 as? OutgoingScheduleInfoMessageAttribute)?.automaticDelay != nil }) as? OutgoingScheduleInfoMessageAttribute
}

func localPrivacySchedulingUnsupported(peer: Peer, media: [Media]) -> Bool {
    if peer.id.namespace == Namespaces.Peer.SecretChat || (peer as? TelegramUser)?.botInfo != nil {
        return true
    }
    return media.contains(where: { ($0 as? TelegramMediaMap)?.liveBroadcastingTimeout != nil || $0 is TelegramMediaAction })
}

func localPrivacyRequestScheduleTime(_ attribute: OutgoingScheduleInfoMessageAttribute, timestamp: Int32) -> Int32 {
    guard let delay = attribute.automaticDelay else { return attribute.scheduleTime }
    return Int32(clamping: Int64(timestamp) + Int64(max(10, min(20, delay))))
}

/// Keep local pending dates and acknowledgement reconciliation on the same deadline sent to
/// Telegram. Upload duration and a restarted queue must not turn an expired date into Send Now.
func rebaseLocalPrivacySchedule(transaction: Transaction, message: Message, timestamp: Int32) -> Message {
    guard let schedule = localPrivacyAutomaticSchedule(message.attributes) else { return message }
    let date = localPrivacyRequestScheduleTime(schedule, timestamp: timestamp)
    guard date != schedule.scheduleTime else { return message }
    let attributes = message.attributes.map { attribute -> MessageAttribute in
        if attribute is OutgoingScheduleInfoMessageAttribute {
            return OutgoingScheduleInfoMessageAttribute(scheduleTime: date, repeatPeriod: schedule.repeatPeriod, automaticDelay: schedule.automaticDelay)
        }
        return attribute
    }
    transaction.updateMessage(message.id, update: { current in
        return .update(StoreMessage(id: current.id, customStableId: nil, globallyUniqueId: current.globallyUniqueId, groupingKey: current.groupingKey, threadId: current.threadId, timestamp: date, flags: StoreMessageFlags(current.flags), tags: current.tags, globalTags: current.globalTags, localTags: current.localTags, forwardInfo: current.forwardInfo.flatMap(StoreMessageForwardInfo.init), authorId: current.author?.id, text: current.text, attributes: attributes, media: current.media))
    })
    return message.withUpdatedAttributes(attributes).withUpdatedTimestamp(date)
}
