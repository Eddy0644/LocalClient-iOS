import UIKit
import Display
import ItemListUI
import NavigationBarNode
import SettingsUI
import TelegramCore
import TelegramPresentationData
import SwiftSignalKit

@objc(Application)
final class Application: UIApplication {}

@objc(AppDelegate)
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        defaultNavigationBarImpl = { presentationData in
            return NavigationBarNode(presentationData: presentationData)
        }
        defaultNavigationBarTransitionRenderer = { bottom, top in
            return makeNavigationBarTransitionRenderer(bottom: bottom, top: top)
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

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let arguments = ProcessInfo.processInfo.arguments
        func argument(_ name: String, fallback: String) -> String {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return fallback }
            return arguments[index + 1]
        }
        let dark = argument("-theme", fallback: "light") == "dark"
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = SettingsHost(page: argument("-page", fallback: "ghost"), language: argument("-language", fallback: "en"), dark: dark)
        self.window = window
        window.makeKeyAndVisible()
    }
}

/// Only the host and in-memory preferences are synthetic; both list controllers are production code.
private final class SettingsHost: UIViewController {
    private let navigation: NavigationController
    private let ghost = ValuePromise(GhostModePreferences(), ignoreRepeated: true)
    private let privacy = ValuePromise(LocalPrivacyPreferences(), ignoreRepeated: true)
    private var ghostValue = GhostModePreferences()
    private var privacyValue = LocalPrivacyPreferences()

    init(page: String, language: String, dark: Bool) {
        let theme = dark ? defaultDarkPresentationTheme : defaultPresentationTheme
        let strings = PresentationStrings(primaryComponent: PresentationStrings.Component(languageCode: language, localizedName: language, pluralizationRulesCode: nil, dict: [:]), secondaryComponent: defaultPresentationStrings.primaryComponent, groupingSeparator: ",")
        let presentation = ItemListPresentationData(theme: theme, fontSize: .regular, strings: strings, nameDisplayOrder: .firstLast, dateTimeFormat: PresentationDateTimeFormat())
        self.navigation = NavigationController(mode: .single, theme: NavigationControllerTheme(presentationTheme: theme))
        super.init(nibName: nil, bundle: nil)
        let controller: ItemListController
        if page == "ghost" {
            controller = ghostModeSettingsController(presentationData: presentation, updatedPresentationData: .single(presentation), preferences: self.ghost.get(), update: { [weak self] option, value in
                guard let self else { return }
                switch option {
                case .dontReadMessages: self.ghostValue.dontReadMessages = value
                case .dontReadStories: self.ghostValue.dontReadStories = value
                case .dontSendOnline: self.ghostValue.dontSendOnline = value
                case .dontSendTyping: self.ghostValue.dontSendTyping = value
                case .goOfflineAutomatically: self.ghostValue.goOfflineAutomatically = value
                }
                self.ghost.set(self.ghostValue)
            })
        } else {
            controller = localPrivacySettingsController(presentationData: presentation, updatedPresentationData: .single(presentation), preferences: self.privacy.get(), updateHideOwnPremium: { [weak self] value in
                guard let self else { return }
                self.privacyValue.hideOwnPremium = value
                self.privacy.set(self.privacyValue)
            }, updateHideWhen: { [weak self] value in
                guard let self else { return }
                self.privacyValue.hideWhen = value
                self.privacy.set(self.privacyValue)
            }, selectPeers: { [weak self] in
                let alert = UIAlertController(title: "Account required", message: "The live peer selector is not part of this account-free visual fixture.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                self?.present(alert, animated: true)
            })
        }
        self.navigation.setViewControllers([controller], animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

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
