import UIKit
import Display
import Postbox
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import ItemListAvatarAndNameInfoItem
import HarnessAppContext
import PeerInfoUI
@testable import TelegramCore
@testable import PeerInfoScreen

/// Hosts the shipping basic-group members pane or search results beside the shipping
/// profile-header item. Only account/event arrangement and the containing layout are fixtures.
/// The full user-profile screen and authenticated supergroup RPCs are not represented here.
final class MemberPresenceProofHost: UIViewController {
    private static let peerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000401))
    private static let otherPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(991000402))
    private static let groupId = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(991000403))

    private let dark: Bool
    private let selectedApproximation: Bool
    private let useSearchResults: Bool
    private let profileList = ListViewImpl()
    private let profileTitle = UILabel()
    private let membersTitle = UILabel()
    private let activityButton = UIButton(type: .system)
    private let renewButton = UIButton(type: .system)
    private var context: HarnessAccountContext?
    private var membersPane: PeerInfoMembersPaneNode?
    private var searchResults: ChannelMembersSearchContainerNode?
    private var hasProfileItem = false
    private let accountDisposable = MetaDisposable()
    private let seedDisposable = MetaDisposable()
    private let profileDisposable = MetaDisposable()
    private let activityDisposable = MetaDisposable()

    init(dark: Bool, selectedApproximation: Bool, useSearchResults: Bool) {
        self.dark = dark
        self.selectedApproximation = selectedApproximation
        self.useSearchResults = useSearchResults
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.accountDisposable.dispose()
        self.seedDisposable.dispose()
        self.profileDisposable.dispose()
        self.activityDisposable.dispose()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = self.dark ? defaultDarkPresentationTheme : defaultPresentationTheme
        self.view.backgroundColor = theme.list.blocksBackgroundColor
        self.profileTitle.text = "Production profile header"
        self.membersTitle.text = self.useSearchResults ? "Production member search" : "Production members pane"
        for label in [self.profileTitle, self.membersTitle] {
            label.font = .preferredFont(forTextStyle: .headline)
            label.textColor = theme.list.itemPrimaryTextColor
            self.view.addSubview(label)
        }
        self.view.addSubview(self.profileList.view)
        self.activityButton.setTitle("Dated activity", for: .normal)
        self.activityButton.accessibilityIdentifier = "member-presence.activity"
        self.activityButton.addTarget(self, action: #selector(self.datedActivityPressed), for: .touchUpInside)
        self.renewButton.setTitle("Next activity", for: .normal)
        self.renewButton.accessibilityIdentifier = "member-presence.renew"
        self.renewButton.addTarget(self, action: #selector(self.nextActivityPressed), for: .touchUpInside)
        for button in [self.activityButton, self.renewButton] {
            button.isEnabled = false
            self.view.addSubview(button)
        }
        self.accountDisposable.set((HarnessAccount.make()
        |> deliverOnMainQueue).start(next: { [weak self] account in
            self?.prepare(account: account)
        }))
    }

    private static func user(id: PeerId, name: String) -> TelegramUser {
        return TelegramUser(id: id, accessHash: .personal(1), firstName: name, lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    }

    private func prepare(account: HarnessAccount) {
        let settings = HarnessSettings()
        settings.useDarkTheme = self.dark
        let context = HarnessAccountContext(account: account, settings: settings)
        self.context = context
        LocalPrivacySettings.shared.update(accountPeerId: account.account.peerId) {
            $0 = LocalPrivacyPreferences(approximatePeerIds: self.selectedApproximation ? [Self.peerId] : [])
        }
        let accountId = account.account.peerId
        let selected = self.selectedApproximation
        self.seedDisposable.set((account.account.postbox.transaction { transaction -> Void in
            transaction.setLocalPresentationAccountPeerId(accountId)
            let group = TelegramGroup(id: Self.groupId, title: "Presence group", photo: [], participantCount: 3, role: .member, membership: .Member, flags: [], defaultBannedRights: TelegramChatBannedRights(flags: [.banAddMembers], untilDate: Int32.max), migrationReference: nil, creationDate: 0, version: 1)
            updatePeersCustom(transaction: transaction, peers: [
                Self.user(id: accountId, name: "This Account"),
                Self.user(id: Self.peerId, name: "Activity Peer"),
                Self.user(id: Self.otherPeerId, name: "Stationary Peer"), group
            ], update: { _, updated in updated })
            transaction.updatePeerCachedData(peerIds: [Self.groupId], update: { _, _ in
                CachedGroupData().withUpdatedParticipants(CachedGroupParticipants(participants: [
                    .creator(id: Self.otherPeerId, rank: nil),
                    .member(id: accountId, invitedBy: Self.otherPeerId, invitedAt: 0, rank: nil),
                    .member(id: Self.peerId, invitedBy: Self.otherPeerId, invitedAt: 0, rank: nil)
                ], version: 1))
            })
            transaction.updatePeerPresencesInternal(presences: [
                Self.peerId: TelegramUserPresence(status: selected ? .present(until: Int32.max) : .recently(isHidden: false), lastActivity: 0),
                Self.otherPeerId: TelegramUserPresence(status: .recently(isHidden: false), lastActivity: 0)
            ], merge: { _, updated in updated })
        }
        |> deliverOnMainQueue).start(completed: { [weak self] in
            self?.installSurfaces(context: context)
        }))
    }

    private func installSurfaces(context: HarnessAccountContext) {
        if self.useSearchResults {
            let search = ChannelMembersSearchContainerNode(context: context, forceTheme: nil, peerId: Self.groupId, mode: .searchMembers, filters: [], searchContext: nil, openPeer: { [weak self] _, _ in
                self?.focusProfile()
            }, updateActivity: { [weak self] searching in
                self?.activityButton.isEnabled = !searching
                self?.renewButton.isEnabled = !searching
            }, pushController: { [weak self] controller in
                self?.present(controller, animated: true)
            })
            self.searchResults = search
            self.view.addSubview(search.view)
            search.searchTextUpdated(text: "Activity")
        } else {
            let membersContext = PeerInfoMembersContext(context: context, peerId: Self.groupId)
            let pane = PeerInfoMembersPaneNode(context: context, peerId: Self.groupId, membersContext: membersContext, addMemberAction: {
                preconditionFailure("the fixture disables member invitations")
            }, action: { [weak self] _, action in
                if case .open = action {
                    self?.focusProfile()
                } else {
                    preconditionFailure("only opening the displayed profile header is arranged")
                }
            })
            self.membersPane = pane
            self.view.addSubview(pane.view)
            self.activityButton.isEnabled = true
            self.renewButton.isEnabled = true
        }
        self.profileDisposable.set((context.account.postbox.peerView(id: Self.peerId)
        |> deliverOnMainQueue).start(next: { [weak self] view in
            guard let self, let peer = view.peers[Self.peerId] else { return }
            let presentation = context.sharedContext.currentPresentationData.with { $0 }
            let item = ItemListAvatarAndNameInfoItem(itemContext: .accountContext(context), presentationData: ItemListPresentationData(presentation), systemStyle: .glass, dateTimeFormat: presentation.dateTimeFormat, mode: .generic, peer: EnginePeer(peer), presence: view.peerPresences[Self.peerId].map(EnginePeer.Presence.init), memberCount: nil, state: ItemListAvatarAndNameInfoItemState(), sectionId: 0, style: .blocks(withTopInset: false, withExtendedBottomInset: false), editingNameUpdated: { _ in
                preconditionFailure("the profile header is not in editing mode")
            }, avatarTapped: { [weak self] in self?.focusProfile() })
            self.profileList.transaction(deleteIndices: [], insertIndicesAndItems: self.hasProfileItem ? [] : [ListViewInsertItem(index: 0, previousIndex: nil, item: item, directionHint: nil)], updateIndicesAndItems: self.hasProfileItem ? [ListViewUpdateItem(index: 0, previousIndex: 0, item: item, directionHint: nil)] : [], options: [.Synchronous, .LowLatency], updateSizeAndInsets: nil, updateOpaqueState: nil, completion: { _ in })
            self.hasProfileItem = true
        }))
        self.view.setNeedsLayout()
    }

    private func focusProfile() {
        UIAccessibility.post(notification: .layoutChanged, argument: self.profileList.view)
    }

    @objc private func datedActivityPressed() {
        self.observeActivity(nearExpiry: true)
    }

    @objc private func nextActivityPressed() {
        self.observeActivity(nearExpiry: false)
    }

    private func observeActivity(nearExpiry: Bool) {
        guard let context = self.context else { return }
        let now = Int32(Date().timeIntervalSince1970)
        // Arrange a delayed but still valid dated activity, not a shorter test-only window.
        // Production keeps its inclusive 30-second deadline and its own UI timers.
        let date = nearExpiry ? now - 25 : now
        self.activityDisposable.set(context.account.postbox.transaction { transaction -> Void in
            updatePeerPresenceLastActivities(transaction: transaction, accountPeerId: context.account.peerId, activities: [Self.peerId: date], observedAt: now)
        }.start())
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        self.profileTitle.frame = CGRect(x: 20, y: safe.top + 12, width: bounds.width - 40, height: 28)
        self.profileList.view.frame = CGRect(x: 0, y: safe.top + 48, width: bounds.width, height: 144)
        self.profileList.transaction(deleteIndices: [], insertIndicesAndItems: [], updateIndicesAndItems: [], options: [.Synchronous, .LowLatency], updateSizeAndInsets: ListViewUpdateSizeAndInsets(size: self.profileList.view.bounds.size, insets: .zero, duration: 0, curve: .Default(duration: nil)), updateOpaqueState: nil, completion: { _ in })
        self.membersTitle.frame = CGRect(x: 20, y: safe.top + 200, width: bounds.width - 40, height: 28)
        let listFrame = CGRect(x: 0, y: safe.top + 240, width: bounds.width, height: max(1, bounds.height - safe.top - safe.bottom - 312))
        let metrics = DeviceMetrics(screenSize: bounds.size, scale: self.view.window?.screen.scale ?? UIScreen.main.scale, statusBarHeight: safe.top, onScreenNavigationHeight: safe.bottom)
        if let pane = self.membersPane, let context = self.context {
            pane.view.frame = listFrame
            let presentation = context.sharedContext.currentPresentationData.with { $0 }
            pane.update(size: listFrame.size, topInset: 0, sideInset: 0, bottomInset: 0, deviceMetrics: metrics, visibleHeight: listFrame.height, isScrollingLockedAtTop: false, expandProgress: 1, navigationHeight: 0, presentationData: presentation, synchronous: true, transition: .immediate)
        }
        if let search = self.searchResults {
            search.view.frame = listFrame
            search.containerLayoutUpdated(ContainerViewLayout(size: listFrame.size, metrics: LayoutMetrics(widthClass: .compact, heightClass: .regular, orientation: .portrait, windowSize: bounds.size), deviceMetrics: metrics, intrinsicInsets: .zero, safeInsets: .zero, reservedCorners: .none, division: nil, additionalInsets: .zero, statusBarHeight: nil, inputHeight: nil, inputHeightIsInteractivellyChanging: false, inVoiceOver: false, presentedInFormSheet: false), navigationBarHeight: 0, transition: .immediate)
        }
        let buttonWidth = (bounds.width - 48) / 2
        self.activityButton.frame = CGRect(x: 16, y: bounds.height - safe.bottom - 56, width: buttonWidth, height: 44)
        self.renewButton.frame = CGRect(x: 32 + buttonWidth, y: bounds.height - safe.bottom - 56, width: buttonWidth, height: 44)
    }
}
