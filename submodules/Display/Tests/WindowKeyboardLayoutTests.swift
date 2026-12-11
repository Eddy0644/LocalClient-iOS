import XCTest
import UIKit
@testable import Display

/// Posts public UIKit notifications to the real Window1/native host and observes the controller's layout.
/// The supplied private keyboard surface deliberately stays at the START frame until after each notification.
final class WindowKeyboardLayoutTests: XCTestCase {
    private final class StatusHost: StatusBarHost {
        let statusBarFrame = CGRect.zero
        var keyboardWindow: UIWindow?
        var keyboardView: UIView?
        let isApplicationInForeground = true
    }

    private final class LayoutController: ViewController {
        var layouts: [ContainerViewLayout] = []
        var transitions: [ContainedViewLayoutTransition] = []

        init() {
            super.init(navigationBarPresentationData: nil)
        }

        required init(coder aDecoder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
            super.containerLayoutUpdated(layout, transition: transition)
            self.layouts.append(layout)
            self.transitions.append(transition)
        }
    }

    private final class ResponderView: UIView {
        var accessoryView: UIView?

        override var canBecomeFirstResponder: Bool {
            return true
        }

        override var inputAccessoryView: UIView? {
            return self.accessoryView
        }

        override var textInputMode: UITextInputMode? {
            return nil
        }
    }

    private final class Fixture {
        let nativeWindow: UIWindow
        let host: WindowHostView
        let statusHost: StatusHost
        let content: Window1
        let controller: LayoutController
        let privateKeyboardView: UIView
        private weak var previousKeyWindow: UIWindow?

        init(frame: CGRect = UIScreen.main.bounds) throws {
            precondition(Thread.isMainThread)
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first(where: { $0.activationState == .foregroundActive }))
            self.previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
            let (nativeWindow, host) = nativeWindowHostView(windowScene: scene)
            self.nativeWindow = nativeWindow
            self.host = host
            nativeWindow.frame = frame
            host.containerView.frame = nativeWindow.bounds
            let privateKeyboardView = UIView()
            self.privateKeyboardView = privateKeyboardView
            let statusHost = StatusHost()
            self.statusHost = statusHost
            statusHost.keyboardWindow = nativeWindow
            statusHost.keyboardView = privateKeyboardView
            privateKeyboardView.isUserInteractionEnabled = false
            nativeWindow.addSubview(privateKeyboardView)
            let content = Window1(hostView: host, statusBarHost: statusHost)
            self.content = content
            let controller = LayoutController()
            self.controller = controller
            content.viewController = controller
            nativeWindow.makeKeyAndVisible()
            self.setFrame(frame)
        }

        func close() {
            self.nativeWindow.endEditing(true)
            self.content.viewController = nil
            self.nativeWindow.isHidden = true
            self.previousKeyWindow?.makeKey()
        }

        func setFrame(_ frame: CGRect) {
            self.nativeWindow.frame = frame
            self.host.containerView.frame = self.nativeWindow.bounds
            self.host.updateSize?(frame.size, 0.0, frame.width > frame.height ? .landscapeLeft : .portrait)
            self.layout()
        }

        func layout() {
            self.nativeWindow.setNeedsLayout()
            self.nativeWindow.layoutIfNeeded()
        }

        func post(_ frame: CGRect, object: UIScreen? = nil, duration: Double = 0.0, curve: UInt = 7) {
            NotificationCenter.default.post(name: UIResponder.keyboardWillChangeFrameNotification, object: object, userInfo: [
                UIResponder.keyboardFrameEndUserInfoKey: NSValue(cgRect: frame),
                UIResponder.keyboardAnimationDurationUserInfoKey: NSNumber(value: duration),
                UIResponder.keyboardAnimationCurveUserInfoKey: NSNumber(value: curve)
            ])
            self.layout()
        }

        func assertHeight(_ height: CGFloat?, file: StaticString = #filePath, line: UInt = #line) {
            guard let layout = self.controller.layouts.last else {
                XCTFail("Window1 must deliver a controller layout", file: file, line: line)
                return
            }
            XCTAssertEqual(layout.size, self.nativeWindow.bounds.size, file: file, line: line)
            if let height {
                XCTAssertEqual(layout.inputHeight ?? -1.0, height, accuracy: 0.001, file: file, line: line)
            } else {
                XCTAssertNil(layout.inputHeight, file: file, line: line)
            }
        }

        func addResponder(accessoryHeight: CGFloat? = nil) -> ResponderView {
            let responder = ResponderView(frame: CGRect(x: 20.0, y: 80.0, width: 100.0, height: 40.0))
            if let accessoryHeight {
                responder.accessoryView = UIView(frame: CGRect(x: 0.0, y: 0.0, width: self.nativeWindow.bounds.width, height: accessoryHeight))
            }
            self.controller.view.addSubview(responder)
            XCTAssertTrue(responder.becomeFirstResponder())
            return responder
        }
    }

    func testNilObjectEndFrameWinsOverStalePrivateStartFrameOnShowAndHide() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let screen = fixture.nativeWindow.screen.bounds
        let shown = CGRect(x: screen.minX, y: screen.maxY - 300.0, width: screen.width, height: 300.0)
        let hidden = shown.offsetBy(dx: 0.0, dy: 300.0)

        for _ in 0 ..< 3 {
            fixture.privateKeyboardView.frame = hidden
            fixture.post(shown)
            fixture.assertHeight(300.0)

            fixture.privateKeyboardView.frame = shown
            fixture.post(hidden)
            fixture.assertHeight(nil)
        }
    }

    func testIPhone12MiniSizedViewportUsesScreenCoordinatesWithNilObject() throws {
        let screen = UIScreen.main.bounds
        let frame = CGRect(x: 0.0, y: screen.maxY - 812.0, width: 375.0, height: 812.0)
        let fixture = try Fixture(frame: frame)
        defer { fixture.close() }
        let shown = CGRect(x: frame.minX, y: frame.maxY - 300.0, width: frame.width, height: 300.0)
        let hidden = shown.offsetBy(dx: 0.0, dy: 300.0)

        fixture.privateKeyboardView.frame = hidden
        fixture.post(shown)
        fixture.assertHeight(300.0)
        fixture.privateKeyboardView.frame = shown
        fixture.post(hidden)
        fixture.assertHeight(nil)
    }

    func testMissingPrivateSurfaceDoesNotErasePublicKeyboardGeometry() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        fixture.statusHost.keyboardView = nil
        fixture.statusHost.keyboardWindow = nil
        let screen = fixture.nativeWindow.screen.bounds
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 300.0, width: screen.width, height: 300.0))
        fixture.assertHeight(300.0)
        fixture.host.isUpdatingOrientationLayout = true
        NotificationCenter.default.post(name: NSNotification.Name("UITextEffectsWindowDidRotateNotification"), object: nil)
        fixture.host.isUpdatingOrientationLayout = false
        fixture.layout()
        fixture.assertHeight(300.0)
        fixture.post(CGRect(x: 0.0, y: screen.maxY, width: screen.width, height: 300.0))
        fixture.assertHeight(nil)
    }

    func testMovingWindowReprojectsLastFrameWithoutAnotherNotification() throws {
        let screen = UIScreen.main.bounds
        var frame = CGRect(x: 20.0, y: 40.0, width: min(350.0, screen.width - 40.0), height: screen.height - 200.0)
        let fixture = try Fixture(frame: frame)
        defer { fixture.close() }
        fixture.post(CGRect(x: screen.minX, y: screen.maxY - 300.0, width: screen.width, height: 300.0))
        fixture.assertHeight(140.0)

        frame.origin.y = 100.0
        fixture.setFrame(frame)
        fixture.assertHeight(200.0)
        frame.origin.x = screen.maxX + 20.0
        fixture.setFrame(frame)
        fixture.assertHeight(nil)
        frame.origin.x = 20.0
        frame.origin.y = -200.0
        fixture.setFrame(frame)
        fixture.assertHeight(nil)
    }

    func testFloatingAndUndockedFramesDoNotReserveBottomInset() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let screen = fixture.nativeWindow.screen.bounds
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 300.0, width: screen.width, height: 300.0))
        fixture.assertHeight(300.0)
        fixture.post(CGRect(x: 40.0, y: screen.maxY - 450.0, width: 320.0, height: 240.0))
        fixture.assertHeight(nil)
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 450.0, width: screen.width, height: 300.0))
        fixture.assertHeight(nil)
    }

    func testHardwareKeyboardBarAndRealResponderAccessoryKeepTheirExistingPolicy() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let screen = fixture.nativeWindow.screen.bounds
        let isTablet = try XCTUnwrap(fixture.controller.layouts.last).deviceMetrics.type == .tablet
        XCTAssertEqual(isTablet, UIDevice.current.userInterfaceIdiom == .pad, "Run the iPad target natively, not in phone compatibility mode")

        fixture.post(CGRect(x: 0.0, y: screen.maxY, width: screen.width, height: 0.0))
        fixture.assertHeight(nil)
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 68.5, width: screen.width, height: 68.5))
        fixture.assertHeight(isTablet ? nil : 68.5)
        let responder = fixture.addResponder(accessoryHeight: 44.0)
        XCTAssertTrue(responder.isFirstResponder)
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 44.0, width: screen.width, height: 44.0))
        fixture.assertHeight(44.0)
        fixture.post(.zero)
        fixture.assertHeight(nil)
    }

    func testHiddenRotationAndInputModeChangeCannotRevivePrivateKeyboardHeight() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let screen = fixture.nativeWindow.screen.bounds
        let responder = fixture.addResponder()
        XCTAssertNil(responder.textInputMode?.primaryLanguage)
        fixture.privateKeyboardView.frame = CGRect(x: 0.0, y: screen.maxY - 260.0, width: screen.width, height: 260.0)
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 300.0, width: screen.width, height: 300.0))
        fixture.assertHeight(300.0)
        NotificationCenter.default.post(name: UITextInputMode.currentInputModeDidChangeNotification, object: nil)
        fixture.post(CGRect(x: 0.0, y: screen.maxY, width: screen.width, height: 0.0))
        fixture.assertHeight(nil)

        fixture.host.isUpdatingOrientationLayout = true
        NotificationCenter.default.post(name: NSNotification.Name("UITextEffectsWindowDidRotateNotification"), object: nil)
        fixture.setFrame(CGRect(x: 0.0, y: 0.0, width: screen.height, height: screen.width))
        fixture.host.isUpdatingOrientationLayout = false
        fixture.layout()
        fixture.assertHeight(nil)

        // Cross the removed input-mode writer's former 100ms deadline. A private view left onscreen must not
        // bring back a keyboard after the public hidden frame, nor depend on whether its surface exists.
        let settled = self.expectation(description: "input-mode callbacks drained")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { settled.fulfill() }
        self.wait(for: [settled], timeout: 1.0)
        fixture.layout()
        fixture.assertHeight(nil)
    }

    func testNotificationDuringPendingResizeIsReprojectedBeforeControllerLayout() throws {
        let screen = UIScreen.main.bounds
        var frame = CGRect(x: 20.0, y: 40.0, width: min(350.0, screen.width - 40.0), height: screen.height - 200.0)
        let fixture = try Fixture(frame: frame)
        defer { fixture.close() }
        fixture.host.isUpdatingOrientationLayout = true
        fixture.post(CGRect(x: 0.0, y: screen.maxY - 300.0, width: screen.width, height: 300.0))
        frame.size.height -= 100.0
        fixture.setFrame(frame)
        fixture.host.isUpdatingOrientationLayout = false
        fixture.layout()
        fixture.assertHeight(40.0)
    }

    func testScreenObjectAndAnimationMetadataReachController() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let screen = fixture.nativeWindow.screen
        fixture.post(CGRect(x: 0.0, y: screen.bounds.maxY - 300.0, width: screen.bounds.width, height: 300.0), object: screen, duration: 0.37, curve: 7)
        fixture.assertHeight(300.0)
        let transition = try XCTUnwrap(fixture.controller.transitions.last)
        guard case let .animated(duration, curve) = transition else {
            XCTFail("The system animation must not become an immediate geometry correction")
            return
        }
        if #available(iOS 26.0, *) {
            XCTAssertEqual(duration, 0.37)
        } else {
            XCTAssertEqual(duration, 0.5)
        }
        guard case .spring = curve else {
            XCTFail("UIKit curve 7 must retain the existing spring transition")
            return
        }
    }

    func testInteractiveDragAndCancellationKeepAuthoritativeBaseHeight() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let screen = fixture.nativeWindow.screen.bounds
        let responder = fixture.addResponder()
        XCTAssertTrue(responder.isFirstResponder)
        fixture.privateKeyboardView.frame = CGRect(x: 0.0, y: screen.maxY - 300.0, width: screen.width, height: 300.0)
        fixture.post(fixture.privateKeyboardView.frame)
        fixture.assertHeight(300.0)
        let recognizer = try XCTUnwrap(fixture.host.containerView.gestureRecognizers?.compactMap { $0 as? WindowPanRecognizer }.first)
        recognizer.began?(CGPoint(x: 100.0, y: screen.height - 400.0))
        recognizer.moved?(CGPoint(x: 100.0, y: screen.height - 150.0))
        fixture.layout()
        fixture.assertHeight(150.0)
        XCTAssertEqual(fixture.controller.layouts.last?.inputHeightIsInteractivellyChanging, true)

        fixture.content.cancelInteractiveKeyboardGestures()
        fixture.layout()
        fixture.assertHeight(300.0)
        XCTAssertEqual(fixture.controller.layouts.last?.inputHeightIsInteractivellyChanging, false)
        fixture.post(CGRect(x: 0.0, y: screen.maxY, width: screen.width, height: 300.0))
        fixture.assertHeight(nil)
    }
}
