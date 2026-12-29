import UIKit
import AsyncDisplayKit
import AccountContext
import ChatControllerInteraction
import ChatListHeaderComponent
@testable import ChatListUI
import ChatSendMessageActionUI
import ComponentFlow
import ContactsPeerItem
import Display
import HarnessAppContext
import ItemListUI
import PeerInfoPaneNode
@testable import PeerInfoScreen
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

private func fixtureUser(_ id: EnginePeer.Id, _ name: String, mutual: Bool = false) -> TelegramUser {
    return TelegramUser(id: id, accessHash: .personal(1), firstName: name, lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: mutual ? [.mutualContact] : [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
}

private func fixturePresentation(_ context: HarnessAccountContext, strings: PresentationStrings) -> PresentationData {
    let p = context.sharedContext.currentPresentationData.with { $0 }
    return PresentationData(strings: strings, theme: p.theme, autoNightModeTriggered: p.autoNightModeTriggered, chatWallpaper: p.chatWallpaper, chatFontSize: p.chatFontSize, chatBubbleCorners: p.chatBubbleCorners, listsFontSize: p.listsFontSize, dateTimeFormat: p.dateTimeFormat, nameDisplayOrder: p.nameDisplayOrder, nameSortOrder: p.nameSortOrder, reduceMotion: p.reduceMotion, largeEmoji: p.largeEmoji)
}

/// The header and menu are the shipping components. The list's scroll position, long-press
/// source and callback readout are fixtures, not an authenticated chat or a delivery claim.
final class ChatsControlsProof: ViewController {
    private let context: HarnessAccountContext
    private let presentation: PresentationData
    private let subscriptions: EngineStorySubscriptions
    private let header = ComponentView<Empty>()
    private let mode = UISegmentedControl(items: ["Expanded", "Collapsed", "Archive"])
    private let send = UIButton(type: .system)
    private let result = UILabel()
    private var layout: ContainerViewLayout?
    private var changes: Disposable?

    init(context: HarnessAccountContext, strings: PresentationStrings) {
        self.context = context
        self.presentation = fixturePresentation(context, strings: strings)
        let items = ["Tara", "Maya", "River"].enumerated().map { index, name in
            EngineStorySubscriptions.Item(peer: .user(fixtureUser(EnginePeer.Id(998000100 + Int64(index)), name)), hasUnseen: true, hasUnseenCloseFriends: false, hasLiveItems: false, hasPending: false, storyCount: 1, unseenCount: 1, lastTimestamp: 1)
        }
        self.subscriptions = EngineStorySubscriptions(accountItem: nil, items: items, hasMoreToken: nil)
        super.init(navigationBarPresentationData: nil)
        self.tabBarItem = UITabBarItem(title: "Chats", image: UIImage(systemName: "bubble.left.and.bubble.right"), tag: 1)
        self.tabBarItem.accessibilityLabel = "Chats tab"
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { self.changes?.dispose() }

    override func loadDisplayNode() {
        super.loadDisplayNode()
        self.displayNode.backgroundColor = self.presentation.theme.list.plainBackgroundColor
        self.mode.selectedSegmentIndex = 0
        self.mode.addTarget(self, action: #selector(self.updateHeader), for: .valueChanged)
        self.result.textColor = self.presentation.theme.list.itemPrimaryTextColor
        self.result.textAlignment = .center
        self.result.text = "Offline menu fixture"
        self.send.accessibilityIdentifier = "controls.send"
        self.send.setImage(UIImage(systemName: "arrow.up.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 32)), for: .normal)
        self.send.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(self.showMenu(_:))))
        for view in [self.mode, self.result, self.send] { self.displayNode.view.addSubview(view) }
        self.changes = (LocalPrivacySettings.shared.signal(accountPeerId: self.context.account.peerId)
        |> map { $0.hideStories } |> distinctUntilChanged |> deliverOnMainQueue).start(next: { [weak self] _ in self?.updateHeader() })
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.layout = layout
        self.updateHeader()
        self.result.frame = CGRect(x: 16, y: layout.size.height * 0.52, width: layout.size.width - 32, height: 44)
        self.send.frame = CGRect(x: layout.size.width - 64, y: layout.size.height - layout.intrinsicInsets.bottom - 100, width: 48, height: 48)
    }

    @objc private func updateHeader() {
        guard let layout = self.layout else { return }
        let archive = self.mode.selectedSegmentIndex == 2
        let hide = LocalPrivacySettings.shared.current(accountPeerId: self.context.account.peerId).hideStories
        let visible = shouldDisplayStoriesInChatListHeader(storySubscriptions: self.subscriptions, isHidden: archive, storiesHidden: hide)
        let expanded = visible && self.mode.selectedSegmentIndex != 1
        let component = ChatListHeaderComponent(
            leftInset: 0, rightInset: 0,
            primaryContent: .init(title: archive ? "Archived Chats" : "Chats", titleComponent: nil, chatListTitle: nil, leftButton: nil, rightButtons: [], backPressed: nil),
            secondaryContent: nil, secondaryTransition: 0, storySubscriptions: visible ? self.subscriptions : nil,
            storiesIncludeHidden: archive, storiesFraction: expanded ? 1 : 0, storiesUnlocked: expanded, uploadProgress: [:],
            context: self.context, theme: self.presentation.theme, strings: self.presentation.strings,
            openStatusSetup: { _ in preconditionFailure("No account status in this fixture") },
            toggleIsLocked: { preconditionFailure("No passcode in this fixture") }
        )
        let size = self.header.update(transition: .immediate, component: AnyComponent(component), environment: {}, containerSize: CGSize(width: layout.size.width, height: 54))
        if let view = self.header.view as? ChatListHeaderComponent.View {
            if view.superview == nil { self.displayNode.view.addSubview(view) }
            view.frame = CGRect(origin: CGPoint(x: 0, y: layout.statusBarHeight ?? 0), size: size)
            let storyList = view.storyPeerListView()
            self.mode.frame = CGRect(x: 16, y: view.frame.maxY + (expanded && storyList != nil ? ChatListNavigationBar.storiesScrollHeight : 0) + 24, width: size.width - 32, height: 36)
            self.mode.accessibilityIdentifier = storyList == nil ? "controls.noStories" : "controls.stories"
        }
    }

    @objc private func showMenu(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let enabled = LocalPrivacySettings.shared.current(accountPeerId: self.context.account.peerId).scheduleMessages
        let sendNow: ((ChatSendMessageActionSheetController.SendParameters?) -> Void)?
        if chatSendMessageSendNowAvailable(automaticSchedulingEnabled: enabled, subject: nil, isEditing: false, isSuggestingPost: false) {
            sendNow = { [weak self] _ in self?.result.text = "Immediate action selected" }
        } else {
            sendNow = nil
        }
        let _ = ChatSendMessageContextScreen.initialData(context: self.context, currentMessageEffectId: nil).startStandalone(next: { [weak self] data in
            guard let self else { return }
            let menu = makeChatSendMessageActionSheetController(
                initialData: data, context: self.context, updatedPresentationData: (self.presentation, .single(self.presentation)), peerId: self.subscriptions.items[0].peer.id,
                params: .sendMessage(.init(isScheduledMessages: false, mediaPreview: nil, mediaCaptionIsAbove: nil, messageEffect: nil, attachment: false, canSendWhenOnline: false, forwardMessageIds: [], canMakePaidContent: false, currentPrice: nil, hasTimers: false, sendPaidMessageStars: nil, isMonoforum: false, sendNow: sendNow)),
                hasEntityKeyboard: false, gesture: nil, sourceSendButton: self.send, textInputSource: nil, emojiViewProvider: nil,
                completion: { [weak self] in self?.send.isEnabled = true },
                sendMessage: { [weak self] mode, _ in self?.result.text = "Selected: \(mode)" },
                schedule: { [weak self] _ in self?.result.text = "Schedule selected" },
                editPrice: { _ in preconditionFailure("No paid media in this fixture") },
                openPremiumPaywall: { _ in preconditionFailure("No effects in this fixture") }
            )
            self.present(menu, in: .current)
        })
    }
}

/// Exercise the actual header and recycled Contacts rows with a deterministic, offline peer set.
final class ContactsControlsProof: ViewController {
    private let context: HarnessAccountContext
    private let presentation: PresentationData
    private let peer: EnginePeer
    private let profile: PeerInfoScreenImpl
    private let header: PeerInfoHeaderNode
    private let contacts = ListViewImpl()
    private var firstIsMutual = true
    private var hasRows = false
    private var layout: ContainerViewLayout?

    init(context: HarnessAccountContext, strings: PresentationStrings) {
        self.context = context
        self.presentation = fixturePresentation(context, strings: strings)
        let id = EnginePeer.Id(998000100)
        self.peer = .user(fixtureUser(id, "Tara"))
        let profile = PeerInfoScreenImpl(context: context, updatedPresentationData: nil, peerId: id, avatarInitiallyExpanded: false, isOpenedFromChat: false, reactionSourceMessageId: nil, callMessages: [])
        self.profile = profile
        self.header = PeerInfoHeaderNode(context: context, controller: profile, avatarInitiallyExpanded: false, isOpenedFromChat: false, isMediaOnly: false, isSettings: false, isMyProfile: false, forumTopicThreadId: nil, chatLocation: .peer(id: id))
        super.init(navigationBarPresentationData: nil)
        self.tabBarItem = UITabBarItem(title: "Contacts", image: UIImage(systemName: "person.2"), tag: 0)
        self.tabBarItem.accessibilityLabel = "Contacts tab"
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadDisplayNode() {
        super.loadDisplayNode()
        self.displayNode.backgroundColor = self.presentation.theme.list.plainBackgroundColor
        self.displayNode.addSubnode(self.header)
        self.displayNode.view.addSubview(self.contacts.view)
        self.header.requestUpdateLayout = { [weak self] _ in self?.layoutRows() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.updateRows()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.layout = layout
        self.layoutRows()
        if !self.hasRows { self.updateRows() }
    }

    private func layoutRows() {
        guard let layout = self.layout else { return }
        let sideInsets = peerInfoSideInsets(layout: layout)
        let state = PeerInfoState(isEditing: false, selectedMessageIds: nil, selectedStoryIds: nil, paneIsReordering: false, updatingAvatar: nil, updatingBio: nil, updatingNote: nil, avatarUploadProgress: nil, highlightedButton: nil, isEditingBirthDate: false, updatingBirthDate: nil, personalChannels: nil)
        let rating = TelegramStarRating(level: 3, currentLevelStars: 1000, stars: 1600, nextLevelStars: 2000)
        let card = WalletCard(address: "offline", balance: 12_500_000_000, stickers: [])
        let height = self.header.update(
            width: layout.size.width, containerHeight: layout.size.height, containerInset: sideInsets.base, sideInsets: sideInsets,
            statusBarHeight: layout.statusBarHeight ?? 0, navigationHeight: (layout.statusBarHeight ?? 0) + 44, presentedInFormSheet: false,
            isMediaOnly: false, contentOffset: 0, paneContainerY: layout.size.height, presentationData: self.presentation, peer: self.peer,
            cachedData: CachedUserData().withUpdatedStarRating(rating).withUpdatedWalletCard(card), threadData: nil, peerNotificationSettings: nil, threadNotificationSettings: nil, globalNotificationSettings: nil,
            statusData: PeerInfoStatusData(text: "last seen recently", isActivity: false, key: nil), panelStatusData: (nil, nil, nil),
            isSecretChat: false, isContact: true, isSettings: false, state: state, profileGiftsContext: nil, screenData: nil, isSearching: false,
            metrics: layout.metrics, deviceMetrics: layout.deviceMetrics, transition: .immediate, additive: false, animateHeader: false
        )
        self.header.frame = CGRect(origin: .zero, size: layout.size)
        self.contacts.view.frame = CGRect(x: 0, y: height + 12, width: layout.size.width, height: max(1, layout.size.height - layout.intrinsicInsets.bottom - height - 12))
        self.contacts.transaction(deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [], options: [.Synchronous, .LowLatency], updateSizeAndInsets: ListViewUpdateSizeAndInsets(size: self.contacts.view.bounds.size, insets: .zero, duration: 0, curve: .Default(duration: nil)), updateOpaqueState: nil, completion: { _ in })
    }

    private func updateRows() {
        guard self.layout != nil else { return }
        let accountId = self.context.account.peerId
        let own = fixtureUser(accountId, "This account").withLocalPresentationContext(accountPeerId: accountId, peerId: accountId) as! TelegramUser
        let users = [fixtureUser(self.peer.id, "Mutual peer", mutual: self.firstIsMutual), fixtureUser(EnginePeer.Id(998000101), "One-way peer"), fixtureUser(EnginePeer.Id(998000102), "Very long contact name that must leave room for the icon", mutual: true), own]
        let rows = users.enumerated().map { index, user -> ContactsPeerItem in
            let peer = EnginePeer.user(user)
            return ContactsPeerItem(presentationData: ItemListPresentationData(self.presentation), systemStyle: .glass, sortOrder: .firstLast, displayOrder: .firstLast, context: self.context, peerMode: .peer, aliasHandling: .standard, peer: .peer(peer: peer, chatPeer: peer), status: .presence(.init(status: .recently(isHidden: false), lastActivity: 0), self.presentation.dateTimeFormat), displayMutualContactIndicator: true, enabled: true, selection: index == 2 ? .selectable(selected: true) : .none, selectionPosition: .left, editing: .init(editable: false, editing: false, revealed: false), index: nil, header: nil, action: { [weak self] _ in
                guard index == 0, let self else { return }
                self.firstIsMutual.toggle()
                self.updateRows()
            })
        }
        let insertions = self.hasRows ? [] : rows.enumerated().map { ListViewInsertItem(index: $0.offset, previousIndex: nil, item: $0.element, directionHint: nil) }
        let updates = self.hasRows ? rows.enumerated().map { ListViewUpdateItem(index: $0.offset, previousIndex: $0.offset, item: $0.element, directionHint: nil) } : []
        self.contacts.transaction(deleteIndices: [], insertIndicesAndItems: insertions, updateIndicesAndItems: updates, options: [.Synchronous, .LowLatency], updateSizeAndInsets: nil, updateOpaqueState: nil, completion: { _ in })
        self.hasRows = true
    }
}
