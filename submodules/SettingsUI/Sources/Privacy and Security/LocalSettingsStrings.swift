import Foundation
import TelegramPresentationData

/// Built-in translations for client-only settings, independent of downloaded language packs.
public struct LocalSettingsStrings: Equatable {
    public enum Key: CaseIterable {
        case back, localPrivacyTitle, hideOwnPremium, premiumInfo, hideWhen, whenInfo
        case approximatePeers, presenceInfo, localInfo, peerSearchPlaceholder
        case ghostTitle, ghostInfo, dontReadMessages, messagesInfo, dontReadStories, storiesInfo
        case dontSendOnline, onlineInfo, dontSendTyping, typingInfo, goOfflineAutomatically, autoOfflineInfo
        case ghostLocalInfo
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
        case .hideOwnPremium:
            return self.isChinese ? "隐藏本账户 Premium" : "Hide My Premium"
        case .premiumInfo:
            return self.isChinese ? "仅在本机将当前账户按非 Premium 显示和使用；不会取消订阅、改变服务器会员状态，也不影响其他用户的 Premium 显示。" : "Display and use this account as non-Premium on this device only. This does not cancel your subscription, change your server-side Premium status, or hide other users’ Premium status."
        case .hideWhen:
            return self.isChinese ? "隐藏“when?”提示" : "Hide “when?” Hint"
        case .whenInfo:
            return self.isChinese ? "独立控制模糊在线状态旁的“when?”提示，不更改在线隐私设置。" : "Independently hide the “when?” hint beside approximate last-seen statuses. This does not change online privacy settings."
        case .approximatePeers:
            return self.isChinese ? "模糊在线状态" : "Approximate Last Seen"
        case .presenceInfo:
            return self.isChinese ? "仅在本机把所选用户的状态显示为“最近”“一周内”“一月内”或“很久以前”，不显示在线或确切时间。可搜索已有私聊（包括非联系人），移除已选用户或清空后点按完成，恢复正常显示。取消不会保存更改。" : "On this device only, show selected users as “recently”, “within a week”, “within a month”, or “a long time ago”, without online status or exact times. Search existing private chats, including non-contacts. Remove users or clear the selection and tap Done to restore normal display. Cancel discards changes."
        case .localInfo:
            return self.isChinese ? "这些选项仅保存于本机，按当前 Telegram 账户独立生效，不上传或同步，不会更改 Telegram 隐私或订阅状态。关闭开关或清空用户列表即可还原。修改后请完全退出并重新打开应用，使所有已缓存页面生效。" : "These options are stored only on this device, separately for each Telegram account. They are not uploaded or synced and do not change Telegram privacy or subscription settings. Turn off the switches or clear the user list to restore defaults. Fully close and reopen the app after changes to refresh all cached screens."
        case .peerSearchPlaceholder:
            return self.isChinese ? "搜索用户或私聊" : "Search Users or Private Chats"
        case .ghostTitle:
            return self.isChinese ? "隐身模式" : "Ghost Mode"
        case .ghostInfo:
            return self.isChinese ? "五个开关相互独立，不是递进档位。它们控制本账户向 Telegram 发送的状态和回执，不只是隐藏界面。隐身并非绝对：服务器仍能看到连接及你主动发送的消息。" : "The five switches are independent, not preset levels. They control status updates and receipts sent to Telegram for this account, not just their appearance. This is not absolute invisibility: the server can still see connections and messages you deliberately send."
        case .dontReadMessages:
            return self.isChinese ? "不发送消息已读回执" : "Don’t Read Messages"
        case .messagesInfo:
            return self.isChinese ? "阅读消息时不向 Telegram 发送已读回执。消息接收和历史同步照常，未读标记可能保留。关闭开关本身不会补发隐身期间的回执；恢复正常阅读后才会更新已读状态。" : "Do not send message read receipts to Telegram when reading messages. Delivery and history syncing continue; unread markers may remain. Turning this off alone does not flush ghost reads. Reading normally afterwards updates read status."
        case .dontReadStories:
            return self.isChinese ? "不发送动态已读回执" : "Don’t Read Stories"
        case .storiesInfo:
            return self.isChinese ? "查看动态时不向 Telegram 发送已读回执。" : "Do not send story read receipts to Telegram when viewing stories."
        case .dontSendOnline:
            return self.isChinese ? "不发送在线状态" : "Don’t Send Online"
        case .onlineInfo:
            return self.isChinese ? "阻止本机主动发送在线状态。不会改变 Telegram 的在线隐私规则，也不能隐藏其他设备的活动。" : "Suppress online status updates from this device. This does not change Telegram’s online privacy rules or hide activity on other devices."
        case .dontSendTyping:
            return self.isChinese ? "不发送正在输入状态" : "Don’t Send Typing"
        case .typingInfo:
            return self.isChinese ? "不向 Telegram 发送正在输入、录音或上传等活动状态；不会阻止实际发送消息或媒体。" : "Do not send typing, recording, or upload activity indicators to Telegram. This does not prevent actually sending messages or media."
        case .goOfflineAutomatically:
            return self.isChinese ? "自动转为离线" : "Go Offline Automatically"
        case .autoOfflineInfo:
            return self.isChinese ? "应用运行时，在活动使本账户上线后约 3 秒内请求转为离线，而非等待闲置。可能短暂显示在线，且无法控制其他设备的在线状态。" : "While the app is running, request offline status within about 3 seconds after activity makes this account go online, rather than waiting for inactivity. You may briefly appear online; other devices’ online status is not controlled."
        case .ghostLocalInfo:
            return self.isChinese ? "仅保存于本机，按账户独立生效，不上传或同步。默认全部关闭；每项修改立即生效。不会撤回已发送的状态或回执，也不影响其他客户端。" : "Stored only on this device, separately for each account; not uploaded or synced. All switches are off by default and changes apply immediately. Previously sent status updates or receipts cannot be undone, and other clients are unaffected."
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

    public func enabledCount(_ count: Int) -> String {
        return self.isChinese ? "已开启 \(count)/5" : "\(count)/5 Enabled"
    }
}
