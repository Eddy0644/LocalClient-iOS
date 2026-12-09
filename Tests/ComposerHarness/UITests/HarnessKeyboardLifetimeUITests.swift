import XCTest

/// Tier 2: real UIKit software keyboard, real focus/dismiss touches, a page action inside the
/// formerly occluded region, and a full-screen navigation round trip. CI must disconnect the
/// simulator hardware keyboard; absence of a software keyboard is a failed precondition, not a skip.
/// Record this class with simctl recordVideo: the attached screenshots name the settled frame phases.
final class HarnessKeyboardLifetimeUITests: XCTestCase {
    private func frame(_ app: XCUIApplication, _ name: String) {
        NSLog("LOCAL_SETTINGS_CAPTURE %.6f %@", Date().timeIntervalSince1970, name)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
    }

    private func waitForKeyboardToHide(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5.0), .completed)
        // A transient hide followed by the old 300 ms focusing callback is the regression.
        let deadline = Date().addingTimeInterval(0.6)
        while Date() < deadline {
            if keyboard.exists {
                XCTFail("the software keyboard reopened after input was dismissed")
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func exercise(_ backend: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-harness-scenario", "keyboard-lifetime", "-harness-backend", backend]
        app.launch()
        defer { app.terminate() }
        let readout = app.otherElements["harness.modelDump"]
        XCTAssertTrue(readout.waitForExistence(timeout: 30.0))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "backend=\(backend)"), object: readout)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 30.0), .completed)
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10.0))
        let restingY = editor.frame.minY
        let pageAction = app.buttons["harness.pageAction"]
        XCTAssertTrue(pageAction.isHittable)
        self.frame(app, "\(backend)-resting")

        for cycle in 1 ... 3 {
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.1)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5.0), "software keyboard required for this proof")
            let marker = ["Q", "W", "E"][cycle - 1]
            app.typeText(marker)
            let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", marker), object: readout)
            XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 5.0), .completed)
            self.frame(app, "\(backend)-cycle\(cycle)-focused")

            app.buttons["harness.dismissInput"].press(forDuration: 0.1)
            self.waitForKeyboardToHide(app)
            XCTAssertEqual(editor.frame.minY, restingY, accuracy: 2.0, "composer did not return to its keyboard-hidden position")
            XCTAssertTrue(pageAction.isHittable)
            pageAction.press(forDuration: 0.1)
            XCTAssertEqual(pageAction.value as? String, "\(cycle)", "the formerly occluded part of the page did not receive its touch")
            self.frame(app, "\(backend)-cycle\(cycle)-dismissed-page-accessible")
        }

        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5.0))
        app.buttons["harness.leavePage"].press(forDuration: 0.1)
        XCTAssertTrue(app.otherElements["harness.keyboardDestination"].waitForExistence(timeout: 5.0))
        self.waitForKeyboardToHide(app)
        let returnButton = app.buttons["harness.returnToComposer"]
        XCTAssertTrue(returnButton.isHittable)
        self.frame(app, "\(backend)-destination-keyboard-hidden")
        returnButton.press(forDuration: 0.1)
        XCTAssertTrue(app.buttons["harness.dismissInput"].waitForExistence(timeout: 5.0))
        self.waitForKeyboardToHide(app)
        XCTAssertTrue(pageAction.isHittable)
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5.0))
        app.typeText("Z")
        let refocused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "Z"), object: readout)
        XCTAssertEqual(XCTWaiter.wait(for: [refocused], timeout: 5.0), .completed)
        self.frame(app, "\(backend)-returned-refocused-typing")
    }

    func testNativeKeyboardDismissalPageAccessAndRefocus() {
        self.exercise("engine")
    }

    func testLegacyKeyboardDismissalPageAccessAndRefocus() {
        self.exercise("legacy")
    }
}
