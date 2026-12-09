import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext

private final class LocalPrivacyControllerArguments {
    let updatePreference: (WritableKeyPath<LocalPrivacyPreferences, Bool>, Bool) -> Void
    let selectPeers: (() -> Void)?

    init(updatePreference: @escaping (WritableKeyPath<LocalPrivacyPreferences, Bool>, Bool) -> Void, selectPeers: (() -> Void)?) {
        self.updatePreference = updatePreference
        self.selectPeers = selectPeers
    }
}

private enum LocalPrivacyEntry: ItemListNodeEntry {
    case ghostMode(PresentationTheme, String, Bool)
    case forceOffline(PresentationTheme, String, Bool)
    case suppressReadReceipts(PresentationTheme, String, Bool)
    case suppressTyping(PresentationTheme, String, Bool)
    case suppressStoryReads(PresentationTheme, String, Bool)
    case scheduleMessages(PresentationTheme, String, Bool)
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
        case .ghostMode, .forceOffline, .suppressReadReceipts, .suppressTyping, .suppressStoryReads, .scheduleMessages, .ghostInfo:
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
        case .forceOffline:
            return 1
        case .suppressReadReceipts:
            return 2
        case .suppressTyping:
            return 3
        case .suppressStoryReads:
            return 4
        case .scheduleMessages:
            return 5
        case .ghostInfo:
            return 6
        case .hideOwnPremium:
            return 7
        case .premiumInfo:
            return 8
        case .hideWhen:
            return 9
        case .whenInfo:
            return 10
        case .approximatePeers:
            return 11
        case .presenceInfo:
            return 12
        case .localInfo:
            return 13
        }
    }

    static func ==(lhs: LocalPrivacyEntry, rhs: LocalPrivacyEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.ghostMode(lhsTheme, lhsText, lhsValue), .ghostMode(rhsTheme, rhsText, rhsValue)),
             let (.forceOffline(lhsTheme, lhsText, lhsValue), .forceOffline(rhsTheme, rhsText, rhsValue)),
             let (.suppressReadReceipts(lhsTheme, lhsText, lhsValue), .suppressReadReceipts(rhsTheme, rhsText, rhsValue)),
             let (.suppressTyping(lhsTheme, lhsText, lhsValue), .suppressTyping(rhsTheme, rhsText, rhsValue)),
             let (.suppressStoryReads(lhsTheme, lhsText, lhsValue), .suppressStoryReads(rhsTheme, rhsText, rhsValue)),
             let (.scheduleMessages(lhsTheme, lhsText, lhsValue), .scheduleMessages(rhsTheme, rhsText, rhsValue)),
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
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.ghostMode, $0) })
        case let .forceOffline(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.forceOffline, $0) })
        case let .suppressReadReceipts(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.suppressReadReceipts, $0) })
        case let .suppressTyping(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.suppressTyping, $0) })
        case let .suppressStoryReads(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.suppressStoryReads, $0) })
        case let .scheduleMessages(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.scheduleMessages, $0) })
        case let .hideOwnPremium(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.hideOwnPremium, $0) })
        case let .hideWhen(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(\.hideWhen, $0) })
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
    updatePreference: @escaping (WritableKeyPath<LocalPrivacyPreferences, Bool>, Bool) -> Void,
    selectPeers: (() -> Void)?
) -> ItemListController {
    let arguments = LocalPrivacyControllerArguments(updatePreference: updatePreference, selectPeers: selectPeers)
    let state = combineLatest(updatedPresentationData, preferences)
    |> deliverOnMainQueue
    |> map { presentationData, preferences -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = LocalSettingsStrings(strings: presentationData.strings)
        let entries: [LocalPrivacyEntry] = [
            .ghostMode(presentationData.theme, strings[.ghostMode], preferences.ghostMode),
            .forceOffline(presentationData.theme, strings[.forceOffline], preferences.forceOffline),
            .suppressReadReceipts(presentationData.theme, strings[.suppressReadReceipts], preferences.suppressReadReceipts),
            .suppressTyping(presentationData.theme, strings[.suppressTyping], preferences.suppressTyping),
            .suppressStoryReads(presentationData.theme, strings[.suppressStoryReads], preferences.suppressStoryReads),
            .scheduleMessages(presentationData.theme, strings[.scheduleMessages], preferences.scheduleMessages),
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
    }, updatePreference: { keyPath, value in
        settings.update(accountPeerId: accountPeerId) { $0[keyPath: keyPath] = value }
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
