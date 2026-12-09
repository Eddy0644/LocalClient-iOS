import XCTest
import UIKit
import Display
import HarnessAppContext
import ChatInputTextNode
import TouchDownGesture
@testable import ComposerHarnessLib

/// The composer's focusing-tap callbacks run 50/300 ms later. Previously a callback from an old
/// tap could call becomeFirstResponder AFTER UIKit had ended editing, raising the keyboard again.
/// Tier 1 runs the real panel's installed callback and UIKit responder transitions without relying
/// on XCUITest being able to deliver a second touch inside that short race window. Tier 2 separately
/// requires the software keyboard to disappear and the formerly occluded page to accept a touch.
final class HarnessKeyboardLifetimeTests: XCTestCase {
    private func arrange(_ backend: HarnessBackend) throws -> (HarnessRootViewController, HarnessPanelHost, ChatRichTextInputNode) {
        let root = try HarnessEngine.root()
        root.setBackend(backend)
        let host = try XCTUnwrap(root.panelHost)
        XCTAssertEqual(host.liveBackend, backend)
        host.setInputContent(HarnessContent.plainText("Draft"))
        HarnessEngine.settle(root, seconds: 0.05)
        return (root, host, try XCTUnwrap(host.panel.richTextInputNode))
    }

    private func tapCallback(_ node: ChatRichTextInputNode) throws -> () -> Void {
        let recognizer = try XCTUnwrap(node.inputView.gestureRecognizers?.compactMap { $0 as? TouchDownGestureRecognizer }.first)
        return try XCTUnwrap(recognizer.touchDown)
    }

    private func textInput(in view: UIView) -> UIKeyInput? {
        for child in view.subviews {
            if let result = self.textInput(in: child) {
                return result
            }
        }
        return view.isFirstResponder ? view as? UIKeyInput : nil
    }

    private func assertCanType(_ node: ChatRichTextInputNode, host: HarnessPanelHost, root: HarnessRootViewController) throws {
        host.panel.ensureFocused()
        XCTAssertTrue(node.isInputFirstResponder)
        node.selectedRange = NSRange(location: node.text.utf16.count, length: 0)
        let previous = node.text
        try XCTUnwrap(self.textInput(in: node.inputView)).insertText("x")
        HarnessEngine.settle(root, seconds: 0.05)
        XCTAssertEqual(host.panel.inputTextState.content.plainText, previous + "x")
    }

    private func assertEndEditingCancelsDeferredTap(_ backend: HarnessBackend) throws {
        let (root, host, node) = try self.arrange(backend)
        defer {
            root.dismissComposerInput()
            root.setBackend(.engine)
        }
        for cycle in 0 ..< 3 {
            try self.assertCanType(node, host: host, root: root)
            try self.tapCallback(node)()
            // This is the same UIKit route as navigation leaving ChatController, not a simulated
            // keyboard height or a synthetic delegate notification.
            XCTAssertTrue(root.view.endEditing(true))
            XCTAssertFalse(node.isInputFirstResponder, "cycle \(cycle): UIKit did not end editing")
            HarnessEngine.settle(root, seconds: 0.4)
            XCTAssertFalse(node.isInputFirstResponder, "cycle \(cycle): an old focusing tap reopened the editor")
            XCTAssertNil(root.view.window?.findFirstResponder())
        }
        try self.assertCanType(node, host: host, root: root)
    }

    func testEndEditingDoesNotRefocusTheLegacyComposer() throws {
        try self.assertEndEditingCancelsDeferredTap(.legacy)
    }

    func testEndEditingDoesNotRefocusTheNativeComposer() throws {
        try self.assertEndEditingCancelsDeferredTap(.engine)
    }

    func testExplicitDismissCancelsANativeFallbackBeforeItEverFocuses() throws {
        let (root, host, node) = try self.arrange(.engine)
        defer { root.dismissComposerInput() }
        XCTAssertFalse(node.isInputFirstResponder)
        try self.tapCallback(node)()
        root.dismissComposerInput()
        HarnessEngine.settle(root, seconds: 0.4)
        XCTAssertFalse(node.isInputFirstResponder)
        try self.assertCanType(node, host: host, root: root)
    }

    func testAnUncancelledNativeFallbackStillFocusesAndAcceptsTyping() throws {
        let (root, host, node) = try self.arrange(.engine)
        defer { root.dismissComposerInput() }
        try self.tapCallback(node)()
        HarnessEngine.settle(root, seconds: 0.4)
        XCTAssertTrue(node.isInputFirstResponder, "a live focusing tap must still recover a tap the editor did not take")
        try self.assertCanType(node, host: host, root: root)
    }

    func testANativeFallbackDoesNotStealFocusFromAnotherInput() throws {
        let (root, _, node) = try self.arrange(.engine)
        let field = UITextField(frame: CGRect(x: 20.0, y: 140.0, width: 200.0, height: 44.0))
        root.view.addSubview(field)
        defer {
            field.resignFirstResponder()
            field.removeFromSuperview()
            root.dismissComposerInput()
        }
        try self.tapCallback(node)()
        XCTAssertTrue(field.becomeFirstResponder())
        HarnessEngine.settle(root, seconds: 0.4)
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertFalse(node.isInputFirstResponder)
        field.insertText("page")
        XCTAssertEqual(field.text, "page")
    }

    func testAPendingTapCannotFocusARemovedPanelOrItsReplacement() throws {
        let (root, oldHost, oldNode) = try self.arrange(.engine)
        defer {
            root.dismissComposerInput()
            root.setBackend(.engine)
        }
        try self.tapCallback(oldNode)()
        root.setBackend(.legacy)
        let replacement = try XCTUnwrap(root.panelHost)
        HarnessEngine.settle(root, seconds: 0.4)
        XCTAssertFalse(oldHost.panel.isFocused)
        XCTAssertFalse(replacement.panel.isFocused)
        XCTAssertNil(oldNode.inputView.window)
    }

    func testActiveCustomInputAndTypingSurviveOrdinaryLayouts() throws {
        for backend: HarnessBackend in [.engine, .legacy] {
            let (root, host, node) = try self.arrange(backend)
            defer {
                node.keyboardInputView = nil
                root.dismissComposerInput()
                root.setBackend(.engine)
            }
            host.panel.ensureFocused()
            let customInput = UIInputView(frame: CGRect(x: 0.0, y: 0.0, width: 402.0, height: 216.0), inputViewStyle: .keyboard)
            node.keyboardInputView = customInput
            node.reloadInputViews()
            host.updatePresentationInterfaceState { $0.updatedInputMode { _ in .media(mode: .other, expanded: nil, focused: false) } }
            for _ in 0 ..< 3 {
                HarnessEngine.settle(root, seconds: 0.05)
                XCTAssertTrue(node.isInputFirstResponder)
                XCTAssertTrue(node.keyboardInputView === customInput)
            }
            node.keyboardInputView = nil
            node.reloadInputViews()
            host.updatePresentationInterfaceState { $0.updatedInputMode { _ in .text } }
            try self.assertCanType(node, host: host, root: root)
            host.panel.ensureUnfocused()
            HarnessEngine.settle(root, seconds: 0.4)
            XCTAssertFalse(node.isInputFirstResponder)
            try self.assertCanType(node, host: host, root: root)
        }
    }
}
