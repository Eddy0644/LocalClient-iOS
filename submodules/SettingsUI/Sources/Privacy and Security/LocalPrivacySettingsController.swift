import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext

private final class LocalPrivacyControllerArguments {
    let updateGhostMode: (Bool) -> Void
    let updateHideOwnPremium: (Bool) -> Void
    let updateHideWhen: (Bool) -> Void
    let selectPeers: (() -> Void)?

    init(updateGhostMode: @escaping (Bool) -> Void, updateHideOwnPremium: @escaping (Bool) -> Void, updateHideWhen: @escaping (Bool) -> Void, selectPeers: (() -> Void)?) {
        self.updateGhostMode = updateGhostMode
        self.updateHideOwnPremium = updateHideOwnPremium
        self.updateHideWhen = updateHideWhen
        self.selectPeers = selectPeers
    }
}

private enum LocalPrivacyEntry: ItemListNodeEntry {
    case ghostMode(PresentationTheme, String, Bool)
    case ghostInfo(PresentationTheme, String)
    case hideOwnPremium(PresentationTheme, String, Bool)
    case premiumInfo(PresentationTheme, String)
    case hideWhen(PresentationTheme, String, Bool)
    case whenInfo(PresentationTheme, String)
    case approximatePeers(PresentationTheme, String, String)
    case presenceInfo(PresentationTheme, String)
    case localInfo(PresentationTheme, String)

    var section: ItemListSectionId {
        switch self {
        case .ghostMode, .ghostInfo:
            return 0
        case .hideOwnPremium, .premiumInfo:
            return 1
        case .hideWhen, .whenInfo:
            return 2
        case .approximatePeers, .presenceInfo:
            return 3
        case .localInfo:
            return 4
        }
    }

    var stableId: Int32 {
        switch self {
        case .ghostMode:
            return 0
        case .ghostInfo:
            return 1
        case .hideOwnPremium:
            return 2
        case .premiumInfo:
            return 3
        case .hideWhen:
            return 4
        case .whenInfo:
            return 5
        case .approximatePeers:
            return 6
        case .presenceInfo:
            return 7
        case .localInfo:
            return 8
        }
    }

    static func ==(lhs: LocalPrivacyEntry, rhs: LocalPrivacyEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.ghostMode(lhsTheme, lhsText, lhsValue), .ghostMode(rhsTheme, rhsText, rhsValue)),
             let (.hideOwnPremium(lhsTheme, lhsText, lhsValue), .hideOwnPremium(rhsTheme, rhsText, rhsValue)),
             let (.hideWhen(lhsTheme, lhsText, lhsValue), .hideWhen(rhsTheme, rhsText, rhsValue)):
            return lhsTheme === rhsTheme && lhsText == rhsText && lhsValue == rhsValue
        case let (.approximatePeers(lhsTheme, lhsText, lhsCount), .approximatePeers(rhsTheme, rhsText, rhsCount)):
            return lhsTheme === rhsTheme && lhsText == rhsText && lhsCount == rhsCount
        case let (.ghostInfo(lhsTheme, lhsText), .ghostInfo(rhsTheme, rhsText)),
             let (.premiumInfo(lhsTheme, lhsText), .premiumInfo(rhsTheme, rhsText)),
             let (.whenInfo(lhsTheme, lhsText), .whenInfo(rhsTheme, rhsText)),
             let (.presenceInfo(lhsTheme, lhsText), .presenceInfo(rhsTheme, rhsText)),
             let (.localInfo(lhsTheme, lhsText), .localInfo(rhsTheme, rhsText)):
            return lhsTheme === rhsTheme && lhsText == rhsText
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
        case let .ghostMode(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: arguments.updateGhostMode)
        case let .hideOwnPremium(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: arguments.updateHideOwnPremium)
        case let .hideWhen(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: arguments.updateHideWhen)
        case let .approximatePeers(_, text, count):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: text, enabled: arguments.selectPeers != nil, label: count, sectionId: self.section, style: .blocks, action: arguments.selectPeers)
        case let .ghostInfo(_, text), let .premiumInfo(_, text), let .whenInfo(_, text), let .presenceInfo(_, text), let .localInfo(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func localPrivacyPeerIsSelectable(_ peer: EnginePeer, accountPeerId: EnginePeer.Id) -> Bool {
    guard peer.id != accountPeerId, !peer.isDeleted, case let .user(user) = peer, user.botInfo == nil else {
        return false
    }
    return true
}

/// Shares the production entries and native controller with account-free visual hosts.
/// Peer selection is disabled when no authenticated selector is available.
func localPrivacySettingsController(
    presentationData: ItemListPresentationData,
    updatedPresentationData: Signal<ItemListPresentationData, NoError>,
    preferences: Signal<LocalPrivacyPreferences, NoError>,
    updateGhostMode: @escaping (Bool) -> Void,
    updateHideOwnPremium: @escaping (Bool) -> Void,
    updateHideWhen: @escaping (Bool) -> Void,
    selectPeers: (() -> Void)?
) -> ItemListController {
    let arguments = LocalPrivacyControllerArguments(updateGhostMode: updateGhostMode, updateHideOwnPremium: updateHideOwnPremium, updateHideWhen: updateHideWhen, selectPeers: selectPeers)
    let state = combineLatest(updatedPresentationData, preferences)
    |> deliverOnMainQueue
    |> map { presentationData, preferences -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = LocalSettingsStrings(strings: presentationData.strings)
        let entries: [LocalPrivacyEntry] = [
            .ghostMode(presentationData.theme, strings[.ghostMode], preferences.ghostMode),
            .ghostInfo(presentationData.theme, strings[.ghostInfo]),
            .hideOwnPremium(presentationData.theme, strings[.hideOwnPremium], preferences.hideOwnPremium),
            .premiumInfo(presentationData.theme, strings[.premiumInfo]),
            .hideWhen(presentationData.theme, strings[.hideWhen], preferences.hideWhen),
            .whenInfo(presentationData.theme, strings[.whenInfo]),
            .approximatePeers(presentationData.theme, strings[.approximatePeers], strings.userCount(preferences.approximatePeerIds.count)),
            .presenceInfo(presentationData.theme, strings[.presenceInfo]),
            .localInfo(presentationData.theme, strings[.localInfo])
        ]
        let controllerState = ItemListControllerState(presentationData: presentationData, title: .text(strings[.localPrivacyTitle]), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: strings[.back]), animateChanges: false)
        let listState = ItemListNodeState(presentationData: presentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(presentationData: presentationData, updatedPresentationData: updatedPresentationData, state: state, tabBarItem: nil)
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

    let controller = localPrivacySettingsController(presentationData: ItemListPresentationData(context.sharedContext.currentPresentationData.with { $0 }), updatedPresentationData: context.sharedContext.presentationData |> map(ItemListPresentationData.init), preferences: settings.signal(accountPeerId: accountPeerId) |> afterDisposed {
        actionsDisposable.dispose()
    }, updateGhostMode: { value in
        settings.update(accountPeerId: accountPeerId) { $0.ghostMode = value }
    }, updateHideOwnPremium: { value in
        settings.update(accountPeerId: accountPeerId) { $0.hideOwnPremium = value }
    }, updateHideWhen: { value in
        settings.update(accountPeerId: accountPeerId) { $0.hideWhen = value }
    }, selectPeers: {
        let selectedPeerIds = settings.current(accountPeerId: accountPeerId).approximatePeerIds
        let strings = LocalSettingsStrings(strings: context.sharedContext.currentPresentationData.with { $0 }.strings)
        let selector = context.sharedContext.makeContactMultiselectionController(ContactMultiselectionControllerParams(
            context: context,
            mode: .chatSelection(ContactMultiselectionControllerMode.ChatSelection(
                title: strings[.approximatePeers],
                searchPlaceholder: strings[.peerSearchPlaceholder],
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

    presentControllerImpl = { [weak controller] selector in
        controller?.present(selector, in: .window(.root), with: ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }
    return controller
}
