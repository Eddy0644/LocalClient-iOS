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

private struct LocalPrivacyEntry: ItemListNodeEntry {
    enum Content: Equatable {
        case toggle(WritableKeyPath<LocalPrivacyPreferences, Bool>, Bool)
        case peers(String)
        case info
    }

    let stableId: Int32
    let section: ItemListSectionId
    let theme: PresentationTheme
    let text: String
    let content: Content

    static func ==(lhs: LocalPrivacyEntry, rhs: LocalPrivacyEntry) -> Bool {
        return lhs.stableId == rhs.stableId && lhs.section == rhs.section && lhs.theme === rhs.theme && lhs.text == rhs.text && lhs.content == rhs.content
    }

    static func <(lhs: LocalPrivacyEntry, rhs: LocalPrivacyEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! LocalPrivacyControllerArguments
        switch self.content {
        case let .toggle(keyPath, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: self.text, value: value, sectionId: self.section, style: .blocks, updated: { arguments.updatePreference(keyPath, $0) })
        case let .peers(count):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: self.text, enabled: arguments.selectPeers != nil, label: count, sectionId: self.section, style: .blocks, action: arguments.selectPeers)
        case .info:
            return ItemListTextItem(presentationData: presentationData, text: .plain(self.text), sectionId: self.section)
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
        // The list is fixed: a paused filter keeps its selection row and its identity.
        var entries: [LocalPrivacyEntry] = []
        func add(_ section: ItemListSectionId, _ key: LocalSettingsStrings.Key, _ content: LocalPrivacyEntry.Content = .info) {
            entries.append(LocalPrivacyEntry(stableId: Int32(entries.count), section: section, theme: presentationData.theme, text: strings[key], content: content))
        }
        func toggle(_ section: ItemListSectionId, _ key: LocalSettingsStrings.Key, _ preference: WritableKeyPath<LocalPrivacyPreferences, Bool>) {
            add(section, key, .toggle(preference, preferences[keyPath: preference]))
        }
        toggle(0, .ghostMode, \.ghostMode)
        toggle(0, .forceOffline, \.forceOffline)
        toggle(0, .suppressReadReceipts, \.suppressReadReceipts)
        toggle(0, .suppressTyping, \.suppressTyping)
        toggle(0, .suppressStoryReads, \.suppressStoryReads)
        toggle(0, .scheduleMessages, \.scheduleMessages)
        add(0, .ghostInfo)
        toggle(1, .hideOwnPremium, \.hideOwnPremium)
        toggle(1, .localPremium, \.localPremium)
        add(1, .premiumInfo)
        toggle(2, .hideStories, \.hideStories)
        toggle(2, .hideProfileLevel, \.hideProfileLevel)
        toggle(2, .hideProfileBalance, \.hideProfileBalance)
        toggle(3, .hideWhen, \.hideWhen)
        toggle(4, .approximateLastSeenEnabled, \.approximateLastSeenEnabled)
        add(4, .approximatePeers, .peers(strings.userCount(preferences.approximatePeerIds.count)))
        add(4, .presenceInfo)
        add(5, .localInfo)
        let controllerState = ItemListControllerState(presentationData: presentationData, title: .text(strings[.localPrivacyTitle]), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: strings[.back]), animateChanges: false)
        let listState = ItemListNodeState(presentationData: presentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(presentationData: presentationData, updatedPresentationData: updatedPresentationData, state: state, tabBarItem: nil)
}

/// Opens the same account-scoped settings from Privacy and Security or the Chats shortcut.
public func localPrivacySettingsController(context: AccountContext) -> ViewController {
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
