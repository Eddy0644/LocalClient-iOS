import Foundation
import TelegramPresentationData

/// Built-in translations for client-only settings, independent of downloaded language packs.
public struct LocalSettingsStrings: Equatable {
    public enum Key: CaseIterable {
        case back, localPrivacyTitle, ghostMode, ghostInfo, hideOwnPremium, premiumInfo, hideWhen, whenInfo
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
            return self.isChinese ? "隐身模式" : "Ghost Mode"
        case .ghostInfo:
            return self.isChinese ? "仅停止这台设备为当前账户主动上报在线状态，开关立即生效。消息、正在输入和已读行为不受影响，仍可能暴露活动，或显示“在线”／“刚刚”。不保证绝对隐身。" : "Stops only this device’s proactive online status reports for this account. Applies immediately. Messages, typing, and reads are unchanged and can still reveal activity or show “online” / “just now”. Does not guarantee invisibility."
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
            return self.isChinese ? "这些选项仅保存于本机，按当前 Telegram 账户独立生效，不上传或同步，不会更改 Telegram 隐私或订阅状态。关闭开关或清空用户列表即可还原。Premium 和在线时间的显示更改可能需要重启应用来刷新已缓存页面；隐身模式无需重启。" : "These options are stored only on this device, separately for each Telegram account. They are not uploaded or synced and do not change Telegram privacy or subscription settings. Turn off the switches or clear the user list to restore defaults. Premium and last-seen display changes may require an app restart to refresh cached screens; Ghost Mode does not."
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
