import UIKit
import ContextControllerImpl
import ContextUI
import Display
import ItemListUI
import NavigationBarNode
import HarnessAppContext
import TabBarUI
@testable import SettingsUI
import TelegramCore
import TelegramPresentationData
import SwiftSignalKit

@objc(Application)
final class Application: UIApplication {
    override func sendEvent(_ event: UIEvent) {
        super.sendEvent(event)
        guard let touches = event.allTouches else { return }
        for touch in touches where touch.phase == .began || touch.phase == .ended || touch.phase == .cancelled {
            NSLog("LOCAL_SETTINGS_TOUCH phase=%ld timestamp=%.6f point=%@", touch.phase.rawValue, touch.timestamp, NSCoder.string(for: touch.location(in: touch.window)))
            for recognizer in touch.gestureRecognizers ?? [] {
                NSLog("LOCAL_SETTINGS_TOUCH recognizer=%@ state=%ld delaysBegan=%d cancelsTouches=%d", NSStringFromClass(type(of: recognizer)), recognizer.state.rawValue, recognizer.delaysTouchesBegan, recognizer.cancelsTouchesInView)
            }
            var view = touch.view
            while let current = view {
                NSLog("LOCAL_SETTINGS_TOUCH view=%@ frame=%@ interactive=%d", NSStringFromClass(type(of: current)), NSCoder.string(for: current.convert(current.bounds, to: touch.window)), current.isUserInteractionEnabled)
                if let control = current as? UISwitch {
                    NSLog("LOCAL_SETTINGS_TOUCH switch enabled=%d tracking=%d on=%d", control.isEnabled, control.isTracking, control.isOn)
                }
                view = current.superview
            }
        }
    }
}

@objc(AppDelegate)
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        defaultNavigationBarImpl = { presentationData in
            return NavigationBarNode(presentationData: presentationData)
        }
        defaultNavigationBarTransitionRenderer = { bottom, top in
            return makeNavigationBarTransitionRenderer(bottom: bottom, top: top)
        }
        // The production send menu builds its action stack via the app delegate's factories.
        makeContextControllerActionsStackNodeImpl = { context, getController, requestDismiss, requestUpdate in
            return ContextControllerActionsStackNodeImpl(context: context, getController: getController, requestDismiss: requestDismiss, requestUpdate: requestUpdate)
        }
        makeContextControllerActionsListStackItemImpl = { id, items, reactionItems, previewReaction, tip, tipSignal, dismissed in
            return ContextControllerActionsListStackItem(id: id, items: items, reactionItems: reactionItems, previewReaction: previewReaction, tip: tip, tipSignal: tipSignal, dismissed: dismissed)
        }
        makeContextActionNodeImpl = { presentationData, action, getController, actionSelected, requestLayout, requestUpdateAction in
            return ContextActionNode(presentationData: presentationData, action: action, getController: getController, actionSelected: actionSelected, requestLayout: requestLayout, requestUpdateAction: requestUpdateAction)
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

@objc(SceneDelegate)
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?
    private var accountDisposable: Disposable?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let arguments = ProcessInfo.processInfo.arguments
        func argument(_ name: String, fallback: String) -> String {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return fallback }
            return arguments[index + 1]
        }
        let dark = argument("-theme", fallback: "light") == "dark"
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        let proof = argument("-proof", fallback: "settings")
        if proof == "controls" {
            window.rootViewController = UIViewController()
            let language = argument("-language", fallback: "en")
            self.accountDisposable = (HarnessAccount.make() |> deliverOnMainQueue).start(next: { [weak window] account in
                let settings = HarnessSettings()
                settings.useDarkTheme = dark
                let context = HarnessAccountContext(account: account, settings: settings)
                window?.rootViewController = SettingsHost(language: language, dark: dark, accountPeerId: account.account.peerId, optionalRows: dark, controls: context)
            })
        } else if proof == "member-presence" {
            window.rootViewController = MemberPresenceProofHost(dark: dark, selectedApproximation: argument("-approximation", fallback: "native") == "selected", useSearchResults: argument("-surface", fallback: "pane") == "search")
        } else {
            window.rootViewController = SettingsHost(
                language: argument("-language", fallback: "en"),
                dark: dark,
                accountPeerId: EnginePeer.Id(Int64(argument("-account", fallback: "900000001")) ?? 900000001),
                optionalRows: argument("-optional-rows", fallback: "yes") == "yes"
            )
        }
        self.window = window
        window.makeKeyAndVisible()
    }
}

/// Fixture data feeds the exact production parent builder and item renderer, not a copied menu.
/// The child uses production account-scoped persistence in this isolated app's data container.
private final class SettingsHost: UIViewController {
    private let navigation: NavigationController
    private let themedStatusBarStyle: UIStatusBarStyle

    init(language: String, dark: Bool, accountPeerId: EnginePeer.Id, optionalRows: Bool, controls: HarnessAccountContext? = nil) {
        self.themedStatusBarStyle = dark ? .lightContent : .darkContent
        let theme = dark ? defaultDarkPresentationTheme : defaultPresentationTheme
        let strings = PresentationStrings(primaryComponent: PresentationStrings.Component(languageCode: language, localizedName: language, pluralizationRulesCode: nil, dict: [:]), secondaryComponent: defaultPresentationStrings.primaryComponent, groupingSeparator: ",")
        let presentation = ItemListPresentationData(theme: theme, fontSize: .regular, strings: strings, nameDisplayOrder: .firstLast, dateTimeFormat: PresentationDateTimeFormat())
        self.navigation = NavigationController(mode: .single, theme: NavigationControllerTheme(presentationTheme: theme))
        super.init(nibName: nil, bundle: nil)

        let accountRequired: () -> Void = { [weak self] in
            let alert = UIAlertController(title: "Authenticated account required", message: "This loginless visual host renders production settings with loading fixture data. Account-backed destinations and peer selection are not exercised here.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
        let openLocalPrivacy: () -> Void = { [weak self] in
            let settings = LocalPrivacySettings.shared
            let controller = localPrivacySettingsController(
                presentationData: presentation,
                updatedPresentationData: .single(presentation),
                preferences: settings.signal(accountPeerId: accountPeerId),
                updatePreference: { keyPath, value in settings.update(accountPeerId: accountPeerId) { $0[keyPath: keyPath] = value } },
                selectPeers: nil
            )
            self?.navigation.pushViewController(controller, animated: true)
        }
        let parent = privacyMenuController(presentation: presentation, optionalRows: optionalRows, accountRequired: accountRequired, openLocalPrivacy: openLocalPrivacy)
        if let controls {
            let tabs = TabBarControllerImpl(theme: theme, strings: strings)
            let chats = ChatsControlsProof(context: controls, strings: strings)
            chats.tabBarItemRepeatedTapAction = (5, openLocalPrivacy)
            let contacts = ContactsControlsProof(context: controls, strings: strings)
            parent.tabBarItem = UITabBarItem(title: "Settings", image: UIImage(systemName: "gearshape"), tag: 2)
            tabs.setControllers([contacts, chats, parent], selectedIndex: 1)
            self.navigation.setViewControllers([tabs], animated: false)
        } else {
            self.navigation.setViewControllers([parent], animated: false)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return self.themedStatusBarStyle
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.addChild(self.navigation)
        self.view.addSubview(self.navigation.view)
        self.navigation.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let insets = self.view.safeAreaInsets
        self.navigation.view.frame = self.view.bounds
        self.navigation.containerLayoutUpdated(ContainerViewLayout(
            size: self.view.bounds.size,
            metrics: LayoutMetrics(widthClass: .compact, heightClass: .regular, orientation: .portrait, windowSize: self.view.bounds.size),
            deviceMetrics: DeviceMetrics(screenSize: self.view.bounds.size, scale: self.view.window?.screen.scale ?? UIScreen.main.scale, statusBarHeight: insets.top, onScreenNavigationHeight: insets.bottom),
            intrinsicInsets: UIEdgeInsets(top: 0, left: 0, bottom: insets.bottom, right: 0), safeInsets: .zero,
            reservedCorners: .none, division: nil, additionalInsets: .zero, statusBarHeight: insets.top,
            inputHeight: nil, inputHeightIsInteractivellyChanging: false, inVoiceOver: false, presentedInFormSheet: false
        ), transition: .immediate)
    }
}

private func privacyMenuController(presentation: ItemListPresentationData, optionalRows: Bool, accountRequired: @escaping () -> Void, openLocalPrivacy: @escaping () -> Void) -> ItemListController {
    let arguments = PrivacyAndSecurityControllerArguments(
        openBlockedUsers: accountRequired,
        openLastSeenPrivacy: accountRequired,
        openGroupsPrivacy: accountRequired,
        openVoiceCallPrivacy: accountRequired,
        openProfilePhotoPrivacy: accountRequired,
        openForwardPrivacy: accountRequired,
        openPhoneNumberPrivacy: accountRequired,
        openVoiceMessagePrivacy: accountRequired,
        openBioPrivacy: accountRequired,
        openBirthdayPrivacy: accountRequired,
        openSavedMusicPrivacy: accountRequired,
        openPasscode: accountRequired,
        openTwoStepVerification: { _ in accountRequired() },
        openPasskeys: accountRequired,
        openActiveSessions: accountRequired,
        toggleArchiveAndMuteNonContacts: { _ in accountRequired() },
        setupAccountAutoremove: accountRequired,
        setupMessageAutoremove: accountRequired,
        openDataSettings: accountRequired,
        openLocalPrivacy: openLocalPrivacy,
        openBrowserSelection: accountRequired,
        openEmailSettings: { _ in accountRequired() },
        openMessagePrivacy: accountRequired,
        openGiftsPrivacy: accountRequired
    )
    let entries = privacyAndSecurityControllerEntries(
        presentationData: presentation,
        state: PrivacyAndSecurityControllerState(),
        privacySettings: nil,
        accessChallengeData: .none,
        blockedPeerCount: 0,
        activeWebsitesCount: optionalRows ? 1 : 0,
        hasTwoStepAuth: false,
        twoStepAuthData: nil,
        hasPasskeys: false,
        displayPasskeys: optionalRows,
        canAutoarchive: false,
        isPremiumDisabled: false,
        isPremium: false,
        loginEmail: optionalRows ? "visual@example.invalid" : nil,
        accountPeer: nil,
        defaultWebBrowser: "Safari",
        appConfiguration: .defaultValue
    )
    let controllerState = ItemListControllerState(presentationData: presentation, title: .text(presentation.strings.PrivacySettings_Title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentation.strings.Common_Back), animateChanges: false)
    let listState = ItemListNodeState(presentationData: presentation, entries: entries, style: .blocks, animateChanges: false)
    return ItemListController(presentationData: presentation, updatedPresentationData: .single(presentation), state: .single((controllerState, (listState, arguments))), tabBarItem: nil)
}
