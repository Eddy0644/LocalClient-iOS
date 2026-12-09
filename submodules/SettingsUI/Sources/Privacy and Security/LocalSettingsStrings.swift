import Foundation
import TelegramPresentationData

/// Built-in translations for client-only settings, independent of downloaded language packs.
public struct LocalSettingsStrings: Equatable {
    public enum Key: CaseIterable {
        case back, localPrivacyTitle, ghostMode, ghostInfo, hideOwnPremium, premiumInfo, hideWhen, whenInfo
        case forceOffline, suppressReadReceipts, suppressTyping, suppressStoryReads, scheduleMessages
        case approximatePeers, presenceInfo, localInfo, peerSearchPlaceholder
    }

    private let isChinese: Bool

    public init(languageCode: String, baseLanguageCode: String? = nil) {
        self.isChinese = languageCode.lowercased().hasPrefix("zh") || (baseLanguageCode?.lowercased().hasPrefix("zh") ?? false)
    }

    public init(strings: PresentationStrings) {
        self.init(languageCode: strings.primaryComponent.languageCode, baseLanguageCode: strings.baseLanguageCode)
    }

    public subscript(key: Key) -> String {
        switch key {
        case .back:
            return self.isChinese ? "返回" : "Back"
        case .localPrivacyTitle:
            return self.isChinese ? "本机隐私" : "Local Privacy"
        case .ghostMode:
            return self.isChinese ? "不报告在线" : "Suppress Online"
        case .forceOffline:
            return self.isChinese ? "主动下线" : "Force Offline"
        case .suppressReadReceipts:
            return self.isChinese ? "不标记消息已读" : "Hide Read Receipts"
        case .suppressTyping:
            return self.isChinese ? "不发送输入状态" : "Hide Typing Activity"
        case .suppressStoryReads:
            return self.isChinese ? "不标记动态已读" : "Hide Story Views"
        case .scheduleMessages:
            return self.isChinese ? "延迟发送 10–20 秒" : "Delay Sends 10–20 Seconds"
        case .ghostInfo:
            return self.isChinese ? "完整隐身请开启以上六项。主动下线会在活动后约 3 秒重新报告离线。已读保护包括语音、视频和话题；本机仍正常阅读。延迟发送使用 Telegram 定时消息，上传完成后等待 10–20 秒，手动定时不变。加密聊天、机器人、实时位置和临时消息不支持时会发送失败，不会改为立即发送。动态回复／回应、转录、其他客户端和网络延迟仍可能暴露活动，不保证绝对隐身。" : "Enable all six for full Ghost protection. Force Offline reports offline about 3 seconds after activity. Read protection includes voice, video and topics; local reading still works. Sends use Telegram scheduling, 10–20 seconds after upload; manual dates stay unchanged. Unsupported secret chats, bots, live locations and ephemeral messages fail instead of sending immediately. Story replies/reactions, transcription, other clients and network delays can still reveal activity. Invisibility is not guaranteed."
        case .hideOwnPremium:
            return self.isChinese ? "隐藏本账户 Premium" : "Hide My Premium"
        case .premiumInfo:
            return self.isChinese ? "仅在本机将当前账户按非 Premium 显示。你未向对方分享在线时间时，也不再显示对方的确切时间。不会取消订阅、改变服务器会员状态，也不影响其他用户的 Premium 显示。" : "Display this account as non-Premium on this device only. When you do not share your last seen with someone, their exact last seen is hidden too. This does not cancel your subscription, change your server-side Premium status, or hide other users’ Premium status."
        case .hideWhen:
            return self.isChinese ? "隐藏“when?”提示" : "Hide “when?” Hint"
        case .whenInfo:
            return self.isChinese ? "独立控制模糊在线状态旁的“when?”提示，不更改在线隐私设置。" : "Independently hide the “when?” hint beside approximate last-seen statuses. This does not change online privacy settings."
        case .approximatePeers:
            return self.isChinese ? "模糊在线状态" : "Approximate Last Seen"
        case .presenceInfo:
            return self.isChinese ? "仅在本机把所选用户的在线时间显示为“最近”“一周内”“一月内”或“很久以前”。消息、已读等活动仍会让其短暂显示在线（约 30 秒），随后恢复模糊状态。可搜索已有私聊（包括非联系人），移除已选用户或清空后点按完成，恢复正常显示。取消不会保存更改。" : "On this device only, show selected users’ last seen as “recently”, “within a week”, “within a month”, or “a long time ago”. Messages, read receipts, and other activity can still show them online briefly (about 30 seconds), then approximate status returns. Search existing private chats, including non-contacts. Remove users or clear the selection and tap Done to restore normal display. Cancel discards changes."
        case .localInfo:
            return self.isChinese ? "设置按账户保存于本机，并供本机共享、通知和 Siri 扩展使用，不同步到其他设备，也不更改 Telegram 隐私规则或订阅。开关立即生效。关闭已读保护不会补发已拦截的回执；已提交的定时消息不会撤回。关闭开关或清空用户列表可恢复默认。" : "Settings are account-specific and shared with this device’s share, notification and Siri extensions, not other devices. They do not change Telegram privacy rules or subscriptions. Switches apply immediately. Disabling read protection does not replay suppressed receipts; submitted scheduled messages are not recalled. Turn off switches or clear the user list to restore defaults."
        case .peerSearchPlaceholder:
            return self.isChinese ? "搜索用户或私聊" : "Search Users or Private Chats"
        }
    }

    public func userCount(_ count: Int) -> String {
        if self.isChinese {
            return "\(count) 位用户"
        } else if count == 0 {
            return "No Users"
        } else if count == 1 {
            return "1 User"
        } else {
            return "\(count) Users"
        }
    }

}
