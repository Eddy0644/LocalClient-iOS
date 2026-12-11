import UIKit
import AsyncDisplayKit
import Display
import NavigationBarNode
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramPresentationData
import AccountContext
import ChatInterfaceState
import ChatPresentationInterfaceState
import ChatTextInputPanelNode
import HarnessAppContext
@testable import TelegramUI

@objc(LifecycleApplication)
final class Application: UIApplication {}

@objc(LifecycleAppDelegate)
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        defaultNavigationBarImpl = { NavigationBarNode(presentationData: $0) }
        defaultNavigationBarTransitionRenderer = { makeNavigationBarTransitionRenderer(bottom: $0, top: $1) }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

private final class SceneStatusBarHost: StatusBarHost {
    weak var scene: UIWindowScene?
    init(scene: UIWindowScene) { self.scene = scene }
    var statusBarFrame: CGRect { self.scene?.statusBarManager?.statusBarFrame ?? .zero }
    // This host deliberately does not inspect UIKit's private keyboard hierarchy.
    // Window1 must deliver public keyboard geometry even without that optional surface.
    var keyboardWindow: UIWindow? { nil }
    var keyboardView: UIView? { nil }
    var isApplicationInForeground: Bool { self.scene?.activationState != .background }
}

@objc(LifecycleSceneDelegate)
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?
    private var mainWindow: Window1?
    private var accountDisposable: Disposable?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let (window, hostView) = nativeWindowHostView(windowScene: scene)
        let mainWindow = Window1(hostView: hostView, statusBarHost: SceneStatusBarHost(scene: scene))
        self.window = window
        self.mainWindow = mainWindow
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        let settings = HarnessSettings()
        settings.backend = ProcessInfo.processInfo.arguments.contains("-engine") ? .engine : .legacy
        self.accountDisposable = (HarnessAccount.make() |> deliverOnMainQueue).start(next: { [weak self] account in
            guard let self else { return }
            let context = HarnessAccountContext(account: account, settings: settings)
            let navigation = NavigationController(mode: .single, theme: NavigationControllerTheme(presentationTheme: defaultPresentationTheme))
            let controller = WindowComposerController(context: context, settings: settings)
            navigation.setViewControllers([controller], animated: false)
            self.mainWindow?.viewController = navigation
        })
    }
}

// The window and navigation layout pipeline is production code. The small screen consumes its
// ContainerViewLayout; it never observes a keyboard notification or writes a keyboard height.
// Account data is isolated/offline. Send uses the production coordinator, enqueue and draft codec,
// not a synthetic "sent" result. This is not an authenticated ChatControllerNode fixture.
private final class WindowComposerController: ViewController {
    private let context: HarnessAccountContext
    private let settings: HarnessSettings
    private var host: HarnessPanelHost!
    private var currentLayout: ContainerViewLayout?
    private let readout = UILabel()
    private let dismissButton = UIButton(type: .system)
    private let leaveButton = UIButton(type: .system)
    private let pageButton = UIButton(type: .system)
    private var scheduledDisposable: Disposable?
    private var setupDisposable: Disposable?
    private var queuedCount = 0
    private var completedCount = 0
    private var pageCount = 0
    private var inputVersion = 0
    private var previousInput = ChatInterfaceState()
    private var persistedDraft = false

    init(context: HarnessAccountContext, settings: HarnessSettings) {
        self.context = context
        self.settings = settings
        super.init(navigationBarPresentationData: nil)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        self.scheduledDisposable?.dispose()
        self.setupDisposable?.dispose()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .white
        self.host = HarnessPanelHost(context: self.context, settings: self.settings, presentController: { [weak self] controller in
            self?.present(controller, in: .window(.root))
        })
        self.host.panel.view.accessibilityIdentifier = "lifecycle.composer"
        self.host.panel.sendActionButtons.accessibilityIdentifier = "lifecycle.send"
        self.displayNode.addSubnode(self.host.panel)
        self.host.panel.updateHeight = { [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.layoutContents(transition: .immediate) }
        }
        self.host.inputStateDidChange = { [weak self] in self?.inputChanged() }
        self.host.panel.sendMessage = { [weak self] in self?.enqueueInput() }
        self.readout.numberOfLines = 0
        self.readout.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        self.readout.textColor = .black
        self.readout.isAccessibilityElement = true
        self.readout.accessibilityIdentifier = "lifecycle.state"
        self.displayNode.view.addSubview(self.readout)
        self.dismissButton.setTitle("Dismiss input", for: .normal)
        self.dismissButton.accessibilityIdentifier = "lifecycle.dismiss"
        self.dismissButton.addTarget(self, action: #selector(self.dismissInput), for: .touchUpInside)
        self.leaveButton.setTitle("Leave page", for: .normal)
        self.leaveButton.accessibilityIdentifier = "lifecycle.leave"
        self.leaveButton.addTarget(self, action: #selector(self.leavePage), for: .touchUpInside)
        self.pageButton.setTitle("Page action", for: .normal)
        self.pageButton.accessibilityIdentifier = "lifecycle.pageAction"
        self.pageButton.accessibilityValue = "0"
        self.pageButton.addTarget(self, action: #selector(self.pageAction), for: .touchUpInside)
        for button in [self.dismissButton, self.leaveButton, self.pageButton] {
            self.displayNode.view.addSubview(button)
        }
        LocalPrivacySettings.shared.update(accountPeerId: self.context.account.peerId) { $0.scheduleMessages = true }
        let selfPeer = TelegramUser(id: self.context.account.peerId, accessHash: nil, firstName: "Local", lastName: "Account", username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        self.setupDisposable = (self.context.account.postbox.transaction { transaction in
            updatePeersCustom(transaction: transaction, peers: [selfPeer, HarnessPanelHost.chatPeer], update: { _, updated in updated })
        } |> deliverOnMainQueue).start(completed: { [weak self] in
            guard let self else { return }
            self.scheduledDisposable = (self.context.account.viewTracker.scheduledMessagesViewForLocation(.peer(peerId: HarnessPanelHost.chatPeer.id, threadId: nil))
            |> deliverOnMainQueue).start(next: { [weak self] view, _, _ in
                guard let self else { return }
                self.queuedCount = view.entries.count
                self.refreshPanel()
            })
            self.refreshPanel()
        })
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.currentLayout = layout
        self.layoutContents(transition: transition)
    }

    private func layoutContents(transition: ContainedViewLayoutTransition) {
        guard let layout = self.currentLayout, let host = self.host else { return }
        let top = (layout.statusBarHeight ?? 0.0) + 12.0
        self.dismissButton.frame = CGRect(x: 12, y: top, width: 150, height: 44)
        self.leaveButton.frame = CGRect(x: layout.size.width - 162, y: top, width: 150, height: 44)
        self.readout.frame = CGRect(x: 16, y: top + 54, width: layout.size.width - 32, height: 126)
        let bottom = layout.insets(options: [.input]).bottom
        let height = host.panel.updateLayout(width: layout.size.width, leftInset: layout.safeInsets.left, rightInset: layout.safeInsets.right, bottomInset: layout.intrinsicInsets.bottom, additionalSideInsets: layout.additionalInsets, maxHeight: max(44, layout.size.height - top - 64 - bottom), maxOverlayHeight: 0, isSecondary: false, transition: transition, interfaceState: host.interfaceState, metrics: layout.metrics, deviceMetrics: layout.deviceMetrics, isMediaInputExpanded: false)
        transition.updateFrame(node: host.panel, frame: CGRect(x: 0, y: layout.size.height - bottom - height - 8, width: layout.size.width, height: height))
        self.pageButton.frame = CGRect(x: 16, y: layout.size.height - layout.intrinsicInsets.bottom - height - 60, width: layout.size.width - 32, height: 44)
        self.refreshReadout()
    }

    private func refreshReadout() {
        guard let host = self.host else { return }
        let text = "Window1 → NavigationController\nbackend=\(host.liveBackend?.rawValue ?? "unavailable")\ninputHeight=\(Int(self.currentLayout?.inputHeight ?? 0))\nqueued=\(self.queuedCount) completed=\(self.completedCount)\npersistedDraft=\(self.persistedDraft)\ntext=\(host.interfaceState.interfaceState.composeInputState.content.plainText)"
        self.readout.text = text
        self.readout.accessibilityValue = text
    }

    private func inputChanged() {
        let current = self.host.interfaceState.interfaceState
        if ChatSendCompletion.inputStateChanged(self.previousInput, current) {
            self.inputVersion += 1
            self.previousInput = current
            self.persist(current)
        }
        self.refreshPanel()
    }

    private func persist(_ state: ChatInterfaceState) {
        let engine = self.context.engine
        let _ = (ChatInterfaceState.update(engine: engine, peerId: HarnessPanelHost.chatPeer.id, threadId: nil, { _ in state })
        |> deliverOnMainQueue).startStandalone(completed: { [weak self] in
            let _ = (engine.peers.getOpaqueChatInterfaceState(peerId: HarnessPanelHost.chatPeer.id, threadId: nil)
            |> deliverOnMainQueue).startStandalone(next: { [weak self] opaque in
                guard let self else { return }
                self.persistedDraft = opaque.map { !ChatInterfaceState.parse($0).composeInputState.isEmpty } ?? false
                self.refreshReadout()
            })
        })
    }

    private func refreshPanel() {
        let items: [ChatTextInputAccessoryItem] = self.queuedCount > 0 && self.host.interfaceState.interfaceState.composeInputState.isEmpty ? [.scheduledMessages] : []
        self.host.updatePresentationInterfaceState { state in
            state.updatedHasScheduledMessages(self.queuedCount > 0).updatedInputTextPanelState { previous in
                ChatTextInputPanelState(accessoryItems: items, contextPlaceholder: previous.contextPlaceholder, mediaRecordingState: previous.mediaRecordingState)
            }
        }
        if self.host.panel.inputTextState != self.host.interfaceState.interfaceState.composeInputState {
            self.host.panel.updateInputTextState(self.host.interfaceState.interfaceState.composeInputState, keepSendButtonEnabled: false, extendedSearchLayout: false, accessoryItems: items, animated: false)
        }
        self.layoutContents(transition: .immediate)
    }

    private func enqueueInput() {
        let sent = self.host.interfaceState.interfaceState
        guard !sent.composeInputState.isEmpty else { return }
        let sentVersion = self.inputVersion
        let action = ChatSendCompletion(correlationId: Int64.random(in: 1 ..< Int64.max), completion: { [weak self] in
            guard let self else { return }
            self.completedCount += 1
            let updated = ChatSendCompletion.preservingNewInput(sentVersion: sentVersion, currentVersion: self.inputVersion, current: self.host.interfaceState.interfaceState, updated: sent.withUpdatedComposeInputState(ChatTextInputState(inputText: NSAttributedString(string: ""))))
            self.host.updatePresentationInterfaceState { $0.updatedInterfaceState { _ in updated } }
            self.previousInput = updated
            self.persist(updated)
            self.refreshPanel()
        })
        let messages = action.prepare(messages: [.message(text: sent.composeInputState.content.plainText, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])])
        let _ = (enqueueMessages(account: self.context.account, peerId: HarnessPanelHost.chatPeer.id, messages: messages)
        |> deliverOnMainQueue).startStandalone(next: { ids in
            action.enqueued(messageIds: ids, waitsForScheduledHistory: false)
        })
    }

    @objc private func dismissInput() { self.host.panel.ensureUnfocused() }
    @objc private func pageAction() {
        self.pageCount += 1
        self.pageButton.accessibilityValue = "\(self.pageCount)"
    }
    @objc private func leavePage() {
        self.host.panel.ensureUnfocused()
        let destination = DestinationController()
        (self.navigationController as? NavigationController)?.pushViewController(destination, animated: true)
    }
    override func viewWillDisappear(_ animated: Bool) {
        self.host?.panel.ensureUnfocused()
        super.viewWillDisappear(animated)
    }
}

private final class DestinationController: ViewController {
    private let backButton = UIButton(type: .system)
    init() { super.init(navigationBarPresentationData: nil) }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .white
        self.backButton.setTitle("Return to composer", for: .normal)
        self.backButton.accessibilityIdentifier = "lifecycle.return"
        self.backButton.addTarget(self, action: #selector(self.goBack), for: .touchUpInside)
        self.displayNode.view.addSubview(self.backButton)
    }
    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.backButton.frame = CGRect(x: 20, y: layout.size.height - 120, width: layout.size.width - 40, height: 44)
    }
    @objc private func goBack() { let _ = self.navigationController?.popViewController(animated: true) }
}
