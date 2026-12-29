import Foundation

/// Built-in translations for client-only settings, independent of downloaded language packs.
public struct LocalSettingsStrings: Equatable {
    public enum Key: CaseIterable {
        case back, localPrivacyTitle, ghostMode, ghostInfo, hideOwnPremium, premiumInfo, hideWhen
        case forceOffline, suppressReadReceipts, suppressTyping, suppressStoryReads, scheduleMessages
        case localPremium, hideStories, hideProfileLevel, hideProfileBalance, mutualContact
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
            return self.isChinese ? "主动下线会在活动约 3 秒后报告离线。延迟从上传完成后算起，普通聊天可长按发送，选“立即发送”跳过本次延迟。不支持定时的消息会发送失败。" : "Force Offline reports you offline about 3 seconds after activity. The delay starts after upload. In regular chats, hold Send and choose Send Now to skip it once. Messages that can’t be scheduled will fail."
        case .hideOwnPremium:
            return self.isChinese ? "隐藏本账户 Premium" : "Hide My Premium"
        case .localPremium:
            return self.isChinese ? "本地 Premium" : "Local Premium"
        case .premiumInfo:
            return self.isChinese ? "两项互斥，仅改变本机显示。隐藏 Premium 后，未向对方分享在线时间时，也看不到对方的准确时间。" : "Choose at most one. This only changes what you see. Hide My Premium also hides exact last seen for people you don’t share yours with."
        case .hideStories:
            return self.isChinese ? "隐藏 Stories" : "Hide Stories"
        case .hideProfileLevel:
            return self.isChinese ? "隐藏他人资料页等级" : "Hide Others’ Profile Levels"
        case .hideProfileBalance:
            return self.isChinese ? "隐藏他人资料页 Money 余额" : "Hide Others’ Money Balances"
        case .mutualContact:
            return self.isChinese ? "双向联系人" : "Mutual contact"
        case .hideWhen:
            return self.isChinese ? "隐藏“when?”提示" : "Hide “when?” Hint"
        case .approximateLastSeenEnabled:
            return self.isChinese ? "模糊在线时间" : "Approximate Last Seen"
        case .approximatePeers:
            return self.isChinese ? "选择用户" : "Selected Users"
        case .presenceInfo:
            return self.isChinese ? "所选用户只显示大致时间，活动后仍可短暂显示在线。关闭后保留名单。" : "Show approximate times for selected users. Activity can still show them online briefly. Turning this off keeps your list."
        case .localInfo:
            return self.isChinese ? "仅对本机当前账户生效，不影响其他设备。" : "These settings apply only to this account on this device."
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
