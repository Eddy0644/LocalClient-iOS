import UIKit

@main
enum Entry {
    static func main() {
        UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, NSStringFromClass(ProbeApplication.self), NSStringFromClass(AppDelegate.self))
    }
}

final class ProbeApplication: UIApplication {
    override func sendEvent(_ event: UIEvent) {
        if let touches = event.allTouches {
            for touch in touches where touch.phase == .began || touch.phase == .ended || touch.phase == .cancelled {
                NSLog("PROBE_BEFORE phase=%ld timestamp=%.6f uptime=%.6f point=%@", touch.phase.rawValue, touch.timestamp, ProcessInfo.processInfo.systemUptime, NSCoder.string(for: touch.location(in: touch.window)))
            }
        }
        super.sendEvent(event)
        if let touches = event.allTouches {
            for touch in touches where touch.phase == .began || touch.phase == .ended || touch.phase == .cancelled {
                NSLog("PROBE_AFTER phase=%ld timestamp=%.6f uptime=%.6f", touch.phase.rawValue, touch.timestamp, ProcessInfo.processInfo.systemUptime)
                for recognizer in touch.gestureRecognizers ?? [] {
                    NSLog("PROBE_RECOGNIZER class=%@ state=%ld", NSStringFromClass(type(of: recognizer)), recognizer.state.rawValue)
                }
                var view = touch.view
                while let current = view {
                    NSLog("PROBE_VIEW class=%@ frame=%@", NSStringFromClass(type(of: current)), NSCoder.string(for: current.convert(current.bounds, to: touch.window)))
                    if let control = current as? UISwitch {
                        NSLog("PROBE_SWITCH on=%d enabled=%d", control.isOn, control.isEnabled)
                    }
                    view = current.superview
                }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Probe", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = ProcessInfo.processInfo.arguments.contains("dark") ? .dark : .light
        window.rootViewController = ProbeController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class ProbeController: UIViewController {
    private let scroller = UIScrollView()
    private let row = UIView()
    private let control = UISwitch()
    private let state = UILabel()
    private var changes = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground
        self.row.backgroundColor = .secondarySystemBackground
        self.row.layer.cornerRadius = 26
        self.row.isAccessibilityElement = true
        self.row.accessibilityLabel = "Probe Switch"
        self.row.accessibilityValue = "Off"
        self.row.accessibilityTraits = .button
        self.control.isAccessibilityElement = false
        self.control.accessibilityElementsHidden = true
        self.control.addTarget(self, action: #selector(self.changed), for: .valueChanged)
        self.row.addSubview(self.control)
        self.view.addSubview(self.row)
        self.state.text = "Off 0"
        self.state.accessibilityIdentifier = "state"
        self.view.addSubview(self.state)
        if ProcessInfo.processInfo.arguments.contains("detached-pan") {
            // The same UIKit topology as ListView: its hidden scroller's pan lives on the backing UIView.
            self.scroller.isHidden = true
            self.scroller.alwaysBounceVertical = true
            self.scroller.contentSize = CGSize(width: 0, height: 20000)
            self.scroller.scrollsToTop = false
            self.scroller.contentInsetAdjustmentBehavior = .never
            self.view.addSubview(self.scroller)
            self.scroller.panGestureRecognizer.cancelsTouchesInView = true
            self.view.addGestureRecognizer(self.scroller.panGestureRecognizer)
            let tracking = UIPanGestureRecognizer(target: self, action: #selector(self.track))
            tracking.cancelsTouchesInView = false
            self.view.addGestureRecognizer(tracking)
        }
        NSLog("PROBE_LAUNCH %@", ProcessInfo.processInfo.arguments.joined(separator: " "))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.row.frame = CGRect(x: 16, y: 146.33333333333334, width: self.view.bounds.width - 32, height: 52)
        self.control.sizeToFit()
        self.control.frame.origin = CGPoint(x: self.row.bounds.width - self.control.bounds.width - 15, y: (52 - self.control.bounds.height) / 2)
        self.state.frame = CGRect(x: 24, y: 220, width: self.view.bounds.width - 48, height: 44)
    }

    @objc private func track(_ recognizer: UIPanGestureRecognizer) {
        NSLog("PROBE_TRACK state=%ld", recognizer.state.rawValue)
    }

    @objc private func changed() {
        self.changes += 1
        let value = self.control.isOn ? "On" : "Off"
        self.row.accessibilityValue = value
        self.state.text = "\(value) \(self.changes)"
        NSLog("PROBE_VALUE_CHANGED on=%d count=%ld uptime=%.6f", self.control.isOn, self.changes, ProcessInfo.processInfo.systemUptime)
    }
}
