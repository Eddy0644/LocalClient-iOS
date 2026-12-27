import XCTest

final class ChatLifecycleUITests: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        NSLog("LOCAL_SETTINGS_CAPTURE %.6f %@", Date().timeIntervalSince1970, name)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
    }

    @MainActor
    private func waitForObservation(_ app: XCUIApplication, _ predicate: NSPredicate, timeout: Double, file: StaticString, line: UInt) {
        let expectation = XCTestExpectation(description: "Observe the application condition")
        // Start observing inside the waiter's deadline, without delaying the first observation by one polling interval.
        let timer = Timer(fire: Date(), interval: 1, repeats: true) { timer in
            if predicate.evaluate(with: app) {
                timer.invalidate()
                expectation.fulfill()
            }
        }
        RunLoop.main.add(timer, forMode: .default)
        defer { timer.invalidate() }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, file: file, line: line)
    }

    @MainActor
    private func waitForState(_ app: XCUIApplication, _ predicate: String, _ arguments: [Any], timeout: Double = 5, file: StaticString = #filePath, line: UInt = #line) {
        let condition = NSPredicate(format: predicate, argumentArray: arguments)
        let observation = NSPredicate { _, _ in
            // Resolve only the live status value, not unrelated attributes of the entire application tree.
            guard let value = app.staticTexts["lifecycle.state"].value as? String else {
                return false
            }
            return condition.evaluate(with: value)
        }
        self.waitForObservation(app, observation, timeout: timeout, file: file, line: line)
    }

    @MainActor
    private func findSnapshot(_ snapshot: XCUIElementSnapshot, type: XCUIElement.ElementType, identifier: String? = nil) -> XCUIElementSnapshot? {
        if snapshot.elementType == type && (identifier == nil || snapshot.identifier == identifier) {
            return snapshot
        }
        for child in snapshot.children {
            if let match = self.findSnapshot(child, type: type, identifier: identifier) {
                return match
            }
        }
        return nil
    }

    @MainActor
    private func waitForKeyboardDismissal(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Inspect a fresh hierarchy, without remote query traversal after UIKit captured it.
        let predicate = NSPredicate { _, _ in
            do {
                return self.findSnapshot(try app.snapshot(), type: .keyboard) == nil
            } catch {
                XCTFail("Unable to capture keyboard hierarchy: \(error)", file: file, line: line)
                return false
            }
        }
        self.waitForObservation(app, predicate, timeout: 5, file: file, line: line)
    }

    @MainActor
    private func exercise(engine: Bool) {
        let app = XCUIApplication()
        if engine { app.launchArguments = ["-engine"] }
        app.launch()
        defer { app.terminate() }
        let backend = engine ? "engine" : "legacy"
        let state = app.staticTexts["lifecycle.state"]
        XCTAssertTrue(state.waitForExistence(timeout: 45))
        self.waitForState(app, "SELF CONTAINS %@", ["backend=\(backend)"])
        // Avoid firstMatch's incremental traversal of the keyboard hierarchy.
        let editor = app.textViews.element(boundBy: 0)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let restingY = editor.frame.minY
        let keyboard = app.keyboards.element(boundBy: 0)
        let page = app.buttons["lifecycle.pageAction"]
        self.capture(app, "window-\(backend)-resting")
        for cycle in 1 ... 3 {
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.2)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
            self.waitForState(app, "NOT (SELF CONTAINS %@)", ["inputHeight=0\n"])
            XCTAssertLessThan(editor.frame.maxY, keyboard.frame.minY + 2, "composer is covered by keyboard")
            XCTAssertLessThan(editor.frame.minY, restingY - 100, "production window did not lift the composer")
            // A fresh simulator can report a Keyboard while showing only the slide-to-type introduction.
            // Complete that system UI, rather than typing through it and dismissing it with the editor.
            if app.staticTexts["Speed up your typing by sliding your finger across the letters to compose a word."].exists {
                self.capture(app, "window-\(backend)-cycle\(cycle)-keyboard-introduction")
                app.buttons["Continue"].tap()
                XCTAssertTrue(keyboard.keys.element(boundBy: 0).waitForExistence(timeout: 5))
            }
            app.typeText("Q")
            self.capture(app, "window-\(backend)-cycle\(cycle)-focused")
            app.buttons["lifecycle.dismiss"].press(forDuration: 0.2)
            self.waitForKeyboardDismissal(app)
            self.waitForState(app, "SELF CONTAINS %@", ["inputHeight=0\n"])
            XCTAssertEqual(editor.frame.minY, restingY, accuracy: 2)
            XCTAssertTrue(page.isHittable)
            page.press(forDuration: 0.2)
            XCTAssertEqual(page.value as? String, "\(cycle)")
            self.capture(app, "window-\(backend)-cycle\(cycle)-dismissed")
        }
        self.waitForState(app, "SELF CONTAINS %@", ["persistedDraft=true"])
        // Tap the production panel's send control; the host sends into real Postbox with no server.
        let send = app.buttons["lifecycle.send"]
        XCTAssertTrue(send.isHittable)
        send.press(forDuration: 0.2)
        self.waitForState(app, "SELF CONTAINS %@ AND SELF CONTAINS %@ AND SELF CONTAINS %@", ["queued=1", "completed=1", "persistedDraft=false"])
        let scheduled = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "scheduled")).firstMatch
        XCTAssertTrue(scheduled.waitForExistence(timeout: 5), "native scheduled-messages shortcut must be visible after accepted enqueue")
        XCTAssertTrue(scheduled.isHittable)
        self.capture(app, "window-\(backend)-scheduled-draft-cleared")
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        app.buttons["lifecycle.leave"].press(forDuration: 0.2)
        let back = app.buttons["lifecycle.return"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        self.waitForKeyboardDismissal(app)
        self.capture(app, "window-\(backend)-destination")
        back.press(forDuration: 0.2)
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(scheduled.isHittable)
        self.waitForState(app, "SELF CONTAINS %@", ["persistedDraft=false"])
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        app.typeText("NewDraft")
        self.waitForState(app, "SELF CONTAINS %@", ["text=NewDraft"])
        XCTAssertLessThan(editor.frame.maxY, keyboard.frame.minY + 2)
        self.capture(app, "window-\(backend)-returned-new-draft")
    }

    @MainActor
    func testLegacyWindowKeyboardAndDelayedSend() { self.exercise(engine: false) }
    @MainActor
    func testEngineWindowKeyboardAndDelayedSend() { self.exercise(engine: true) }
}
