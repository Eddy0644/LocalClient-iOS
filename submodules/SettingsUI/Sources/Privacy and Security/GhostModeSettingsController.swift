import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext

public enum GhostModeOption: Int, CaseIterable {
    case dontReadMessages, dontReadStories, dontSendOnline, dontSendTyping, goOfflineAutomatically

    var titleKey: LocalSettingsStrings.Key {
        switch self {
        case .dontReadMessages: return .dontReadMessages
        case .dontReadStories: return .dontReadStories
        case .dontSendOnline: return .dontSendOnline
        case .dontSendTyping: return .dontSendTyping
        case .goOfflineAutomatically: return .goOfflineAutomatically
        }
    }

    var infoKey: LocalSettingsStrings.Key {
        switch self {
        case .dontReadMessages: return .messagesInfo
        case .dontReadStories: return .storiesInfo
        case .dontSendOnline: return .onlineInfo
        case .dontSendTyping: return .typingInfo
        case .goOfflineAutomatically: return .autoOfflineInfo
        }
    }

    func value(in preferences: GhostModePreferences) -> Bool {
        switch self {
        case .dontReadMessages: return preferences.dontReadMessages
        case .dontReadStories: return preferences.dontReadStories
        case .dontSendOnline: return preferences.dontSendOnline
        case .dontSendTyping: return preferences.dontSendTyping
        case .goOfflineAutomatically: return preferences.goOfflineAutomatically
        }
    }

    func update(_ preferences: inout GhostModePreferences, value: Bool) {
        switch self {
        case .dontReadMessages: preferences.dontReadMessages = value
        case .dontReadStories: preferences.dontReadStories = value
        case .dontSendOnline: preferences.dontSendOnline = value
        case .dontSendTyping: preferences.dontSendTyping = value
        case .goOfflineAutomatically: preferences.goOfflineAutomatically = value
        }
    }
}

private struct GhostModeEntry: ItemListNodeEntry {
    let stableId: Int32
    let section: ItemListSectionId
    let theme: PresentationTheme
    let text: String
    let option: GhostModeOption?
    let value: Bool

    static func ==(lhs: GhostModeEntry, rhs: GhostModeEntry) -> Bool {
        return lhs.stableId == rhs.stableId && lhs.section == rhs.section && lhs.theme === rhs.theme && lhs.text == rhs.text && lhs.option == rhs.option && lhs.value == rhs.value
    }

    static func <(lhs: GhostModeEntry, rhs: GhostModeEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        if let option = self.option {
            let update = arguments as! (GhostModeOption, Bool) -> Void
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: self.text, value: self.value, sectionId: self.section, style: .blocks, updated: { value in
                update(option, value)
            })
        } else {
            return ItemListTextItem(presentationData: presentationData, text: .plain(self.text), sectionId: self.section)
        }
    }
}

/// Context-free construction also allows the real screen to be hosted without a signed-in account.
public func ghostModeSettingsController(
    presentationData: ItemListPresentationData,
    updatedPresentationData: Signal<ItemListPresentationData, NoError>,
    preferences: Signal<GhostModePreferences, NoError>,
    update: @escaping (GhostModeOption, Bool) -> Void
) -> ItemListController {
    let state = combineLatest(updatedPresentationData, preferences)
    |> deliverOnMainQueue
    |> map { presentationData, preferences -> (ItemListControllerState, (ItemListNodeState, (GhostModeOption, Bool) -> Void)) in
        let strings = LocalSettingsStrings(strings: presentationData.strings)
        var entries = [GhostModeEntry(stableId: 0, section: 0, theme: presentationData.theme, text: strings.enabledCount(preferences.enabledCount) + "\n\n" + strings[.ghostInfo], option: nil, value: false)]
        for option in GhostModeOption.allCases {
            let section = Int32(option.rawValue + 1)
            entries.append(GhostModeEntry(stableId: section * 2 - 1, section: section, theme: presentationData.theme, text: strings[option.titleKey], option: option, value: option.value(in: preferences)))
            entries.append(GhostModeEntry(stableId: section * 2, section: section, theme: presentationData.theme, text: strings[option.infoKey], option: nil, value: false))
        }
        entries.append(GhostModeEntry(stableId: 11, section: 6, theme: presentationData.theme, text: strings[.ghostLocalInfo], option: nil, value: false))
        let controllerState = ItemListControllerState(presentationData: presentationData, title: .text(strings[.ghostTitle]), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: strings[.back]), animateChanges: false)
        let listState = ItemListNodeState(presentationData: presentationData, entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, update))
    }
    return ItemListController(presentationData: presentationData, updatedPresentationData: updatedPresentationData, state: state, tabBarItem: nil)
}

public func ghostModeSettingsController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId
    let settings = GhostModeSettings.shared
    return ghostModeSettingsController(
        presentationData: ItemListPresentationData(context.sharedContext.currentPresentationData.with { $0 }),
        updatedPresentationData: context.sharedContext.presentationData |> map(ItemListPresentationData.init),
        preferences: settings.signal(accountPeerId: accountPeerId),
        update: { option, value in
            settings.update(accountPeerId: accountPeerId) { preferences in
                option.update(&preferences, value: value)
            }
        }
    )
}
