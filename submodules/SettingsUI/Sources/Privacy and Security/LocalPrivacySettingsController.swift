import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext

private final class LocalPrivacyControllerArguments {
    let updateHideOwnPremium: (Bool) -> Void
    let updateHideWhen: (Bool) -> Void
    let selectPeers: () -> Void

    init(updateHideOwnPremium: @escaping (Bool) -> Void, updateHideWhen: @escaping (Bool) -> Void, selectPeers: @escaping () -> Void) {
        self.updateHideOwnPremium = updateHideOwnPremium
        self.updateHideWhen = updateHideWhen
        self.selectPeers = selectPeers
    }
}

private enum LocalPrivacyEntry: ItemListNodeEntry {
    case hideOwnPremium(PresentationTheme, Bool)
    case premiumInfo(PresentationTheme)
    case hideWhen(PresentationTheme, Bool)
    case whenInfo(PresentationTheme)
    case approximatePeers(PresentationTheme, Int)
    case presenceInfo(PresentationTheme)
    case localInfo(PresentationTheme)

    var section: ItemListSectionId {
        switch self {
        case .hideOwnPremium, .premiumInfo:
            return 0
        case .hideWhen, .whenInfo:
            return 1
        case .approximatePeers, .presenceInfo:
            return 2
        case .localInfo:
            return 3
        }
    }

    var stableId: Int32 {
        switch self {
        case .hideOwnPremium:
            return 0
        case .premiumInfo:
            return 1
        case .hideWhen:
            return 2
        case .whenInfo:
            return 3
        case .approximatePeers:
            return 4
        case .presenceInfo:
            return 5
        case .localInfo:
            return 6
        }
    }

    static func ==(lhs: LocalPrivacyEntry, rhs: LocalPrivacyEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.hideOwnPremium(lhsTheme, lhsValue), .hideOwnPremium(rhsTheme, rhsValue)),
             let (.hideWhen(lhsTheme, lhsValue), .hideWhen(rhsTheme, rhsValue)):
            return lhsTheme === rhsTheme && lhsValue == rhsValue
        case let (.approximatePeers(lhsTheme, lhsCount), .approximatePeers(rhsTheme, rhsCount)):
            return lhsTheme === rhsTheme && lhsCount == rhsCount
        case let (.premiumInfo(lhsTheme), .premiumInfo(rhsTheme)),
             let (.whenInfo(lhsTheme), .whenInfo(rhsTheme)),
             let (.presenceInfo(lhsTheme), .presenceInfo(rhsTheme)),
             let (.localInfo(lhsTheme), .localInfo(rhsTheme)):
            return lhsTheme === rhsTheme
        default:
            return false
        }
    }

    static func <(lhs: LocalPrivacyEntry, rhs: LocalPrivacyEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! LocalPrivacyControllerArguments
        switch self {
        case let .hideOwnPremium(_, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: "隐藏本账户 Premium", value: value, sectionId: self.section, style: .blocks, updated: arguments.updateHideOwnPremium)
        case .premiumInfo:
            return ItemListTextItem(presentationData: presentationData, text: .plain("仅在本机将当前账户按非 Premium 显示和使用；不会取消订阅、改变服务器会员状态，也不影响其他用户的 Premium 显示。"), sectionId: self.section)
        case let .hideWhen(_, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: "隐藏“when?”提示", value: value, sectionId: self.section, style: .blocks, updated: arguments.updateHideWhen)
        case .whenInfo:
            return ItemListTextItem(presentationData: presentationData, text: .plain("独立控制模糊在线状态旁的“when?”提示，不更改在线隐私设置。"), sectionId: self.section)
        case let .approximatePeers(_, count):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: "模糊在线状态", label: "\(count) 位用户", sectionId: self.section, style: .blocks, action: arguments.selectPeers)
        case .presenceInfo:
            return ItemListTextItem(presentationData: presentationData, text: .plain("仅在本机把所选用户的状态显示为“最近”“一周内”“一月内”或“很久以前”，不显示在线或确切时间。可搜索已有私聊（包括非联系人），移除已选用户或清空后点按完成，恢复正常显示。取消不会保存更改。"), sectionId: self.section)
        case .localInfo:
            return ItemListTextItem(presentationData: presentationData, text: .plain("这些选项仅保存于本机，按当前 Telegram 账户独立生效，不上传或同步，不会更改 Telegram 隐私或订阅状态。关闭开关或清空用户列表即可还原。修改后请完全退出并重新打开应用，使所有已缓存页面生效。"), sectionId: self.section)
        }
    }
}

private func localPrivacyPeerIsSelectable(_ peer: EnginePeer, accountPeerId: EnginePeer.Id) -> Bool {
    guard peer.id != accountPeerId, !peer.isDeleted, case let .user(user) = peer, user.botInfo == nil else {
        return false
    }
    return true
}

func localPrivacySettingsController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let settings = LocalPrivacySettings.shared
    let actionsDisposable = DisposableSet()
    let selectionDisposable = MetaDisposable()
    let saveSelectionDisposable = MetaDisposable()
    actionsDisposable.add(selectionDisposable)
    actionsDisposable.add(saveSelectionDisposable)

    var presentControllerImpl: ((ViewController) -> Void)?

    let arguments = LocalPrivacyControllerArguments(updateHideOwnPremium: { value in
        settings.update(accountPeerId: accountPeerId) { $0.hideOwnPremium = value }
    }, updateHideWhen: { value in
        settings.update(accountPeerId: accountPeerId) { $0.hideWhen = value }
    }, selectPeers: {
        let selectedPeerIds = settings.current(accountPeerId: accountPeerId).approximatePeerIds
        let selector = context.sharedContext.makeContactMultiselectionController(ContactMultiselectionControllerParams(
            context: context,
            mode: .chatSelection(ContactMultiselectionControllerMode.ChatSelection(
                title: "模糊在线状态",
                searchPlaceholder: "搜索用户或私聊",
                selectedChats: selectedPeerIds,
                additionalCategories: nil,
                chatListFilters: nil,
                onlyUsers: true,
                disableChannels: true,
                disableBots: true
            )),
            filters: [.excludeSelf, .excludeBots],
            isPeerEnabled: { peer in
                return localPrivacyPeerIsSelectable(peer, accountPeerId: accountPeerId)
            },
            alwaysEnabled: true
        ))
        selectionDisposable.set((selector.result
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak selector] result in
            guard case let .result(peerIds, _) = result else {
                return
            }
            let selectedIds = peerIds.compactMap { peerId -> EnginePeer.Id? in
                guard case let .peer(id) = peerId else {
                    return nil
                }
                return id
            }
            if selectedIds.isEmpty {
                settings.update(accountPeerId: accountPeerId) { $0.approximatePeerIds = [] }
                selector?.dismiss()
                return
            }
            // Engine data reads are local; saving never invokes Telegram's privacy APIs.
            saveSelectionDisposable.set((context.engine.data.get(
                EngineDataMap(selectedIds.map(TelegramEngine.EngineData.Item.Peer.Peer.init))
            )
            |> deliverOnMainQueue).start(next: { [weak selector] peerMap in
                var updatedIds = Set<EnginePeer.Id>()
                for id in selectedIds {
                    if let maybePeer = peerMap[id], let peer = maybePeer, localPrivacyPeerIsSelectable(peer, accountPeerId: accountPeerId) {
                        updatedIds.insert(id)
                    }
                }
                settings.update(accountPeerId: accountPeerId) { $0.approximatePeerIds = updatedIds }
                selector?.dismiss()
            }))
        }))
        presentControllerImpl?(selector)
    })

    let signal = combineLatest(context.sharedContext.presentationData, settings.signal(accountPeerId: accountPeerId))
    |> deliverOnMainQueue
    |> map { presentationData, preferences -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let entries: [LocalPrivacyEntry] = [
            .hideOwnPremium(presentationData.theme, preferences.hideOwnPremium),
            .premiumInfo(presentationData.theme),
            .hideWhen(presentationData.theme, preferences.hideWhen),
            .whenInfo(presentationData.theme),
            .approximatePeers(presentationData.theme, preferences.approximatePeerIds.count),
            .presenceInfo(presentationData.theme),
            .localInfo(presentationData.theme)
        ]
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("本机隐私"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back), animateChanges: false)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    |> afterDisposed {
        actionsDisposable.dispose()
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] selector in
        controller?.present(selector, in: .window(.root), with: ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }
    return controller
}
