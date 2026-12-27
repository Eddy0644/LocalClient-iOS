import Foundation

/// Built-in translations for client-only settings, independent of downloaded language packs.
public struct LocalSettingsStrings: Equatable {
    public enum Key: CaseIterable {
        case back, localPrivacyTitle, ghostMode, ghostInfo, hideOwnPremium, premiumInfo, hideWhen, whenInfo
        case forceOffline, suppressReadReceipts, suppressTyping, suppressStoryReads, scheduleMessages
        case localPremium, hideStories, hideProfileLevel, appearanceInfo, mutualContact
        case approximateLastSeenEnabled, approximatePeers, presenceInfo, localInfo, peerSearchPlaceholder
    }

    private let isChinese: Bool

    public init(languageCode: String, baseLanguageCode: String? = nil) {
        self.isChinese = languageCode.lowercased().hasPrefix("zh") || (baseLanguageCode?.lowercased().hasPrefix("zh") ?? false)
    }

    public init(strings: PresentationStrings) {
        self.init(languageCode: strings.primaryComponent.languageCode, baseLanguageCode: strings.baseLanguageCode)
    }

    /// Prefer the native Send Now translation in other language packs.
    public static func sendNowTitle(strings: PresentationStrings) -> String {
        return LocalSettingsStrings(strings: strings).isChinese ? "立即发送" : strings.ScheduledMessages_SendNow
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
            return self.isChinese ? "完整隐身请开启以上六项。主动下线会在活动后约 3 秒重新报告离线。已读保护包括语音、视频和话题；本机仍正常阅读。延迟发送使用 Telegram 定时消息，上传完成后等待 10–20 秒，手动定时不变。普通聊天长按发送并选择“立即发送”，仅本次跳过延迟。加密聊天、机器人、实时位置和临时消息不支持时会发送失败，不会改为立即发送。动态回复／回应、转录、其他客户端和网络延迟仍可能暴露活动，不保证绝对隐身。" : "Enable all six for full Ghost protection. Force Offline reports offline about 3 seconds after activity. Read protection includes voice, video and topics; local reading still works. Sends use Telegram scheduling, 10–20 seconds after upload; manual dates stay unchanged. In a regular chat, hold Send and choose Send Now to skip the delay once. Unsupported secret chats, bots, live locations and ephemeral messages fail instead of sending immediately. Story replies/reactions, transcription, other clients and network delays can still reveal activity. Invisibility is not guaranteed."
        case .hideOwnPremium:
            return self.isChinese ? "隐藏本账户 Premium" : "Hide My Premium"
        case .localPremium:
            return self.isChinese ? "本地 Premium" : "Local Premium"
        case .premiumInfo:
            return self.isChinese ? "两项只能开启一项。仅改变本机上当前账户的 Premium 显示，不会开通或取消订阅，也不会获得服务器权益。隐藏 Premium 后，若你未向对方分享在线时间，也不再显示对方的确切时间。" : "Choose one or neither. These switches only change how your account appears here, not your subscription or server privileges. Hide My Premium also hides exact last seen for people you do not share yours with."
        case .hideStories:
            return self.isChinese ? "隐藏 Stories" : "Hide Stories"
        case .hideProfileLevel:
            return self.isChinese ? "隐藏他人资料页等级" : "Hide Others’ Profile Levels"
        case .mutualContact:
            return self.isChinese ? "双向联系人" : "Mutual contact"
        case .appearanceInfo:
            return self.isChinese ? "隐藏动态入口不会更改关注或已读状态。隐藏等级只移除他人在线时间旁的图标，不影响自己的资料页。" : "Hiding Stories does not change subscriptions or mark stories as seen. Hiding levels removes the badge beside other people’s last seen, not your own."
        case .hideWhen:
            return self.isChinese ? "隐藏“when?”提示" : "Hide “when?” Hint"
        case .whenInfo:
            return self.isChinese ? "独立控制模糊在线状态旁的“when?”提示，不更改在线隐私设置。" : "Independently hide the “when?” hint beside approximate last-seen statuses. This does not change online privacy settings."
        case .approximateLastSeenEnabled:
            return self.isChinese ? "模糊在线时间" : "Approximate Last Seen"
        case .approximatePeers:
            return self.isChinese ? "选择用户" : "Selected Users"
        case .presenceInfo:
            return self.isChinese ? "仅在本机将所选用户的在线时间显示为最近、一周内、一月内或很久以前。消息和已读等活动仍可短暂显示在线（约 30 秒）。关闭开关会保留名单，重新开启即可恢复。可搜索已有私聊，包括非联系人；点按完成保存。" : "Only selected users appear as recently, within a week, within a month, or a long time ago. Messages and read receipts can still show them online briefly (about 30 seconds). Turn this off to pause without losing the list. Search existing private chats, including non-contacts, and tap Done to save."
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
