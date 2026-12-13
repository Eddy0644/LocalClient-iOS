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
        let expectation = XCTestExpectation(description: "Observe a fresh application hierarchy")
        // Start observing inside the waiter's deadline, without delaying the first snapshot by one polling interval.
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
            do {
                guard let state = self.findSnapshot(try app.snapshot(), type: .staticText, identifier: "lifecycle.state"), state.value is String else {
                    return false
                }
                return condition.evaluate(with: state)
            } catch {
                XCTFail("Unable to capture state hierarchy: \(error)", file: file, line: line)
                return false
            }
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
        self.waitForState(app, "value CONTAINS %@", ["backend=\(backend)"])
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
            self.waitForState(app, "NOT (value CONTAINS %@)", ["inputHeight=0\n"])
            XCTAssertLessThan(editor.frame.maxY, keyboard.frame.minY + 2, "composer is covered by keyboard")
            XCTAssertLessThan(editor.frame.minY, restingY - 100, "production window did not lift the composer")
            app.typeText("Q")
            self.capture(app, "window-\(backend)-cycle\(cycle)-focused")
            app.buttons["lifecycle.dismiss"].press(forDuration: 0.2)
            self.waitForKeyboardDismissal(app)
            self.waitForState(app, "value CONTAINS %@", ["inputHeight=0\n"])
            XCTAssertEqual(editor.frame.minY, restingY, accuracy: 2)
            XCTAssertTrue(page.isHittable)
            page.press(forDuration: 0.2)
            XCTAssertEqual(page.value as? String, "\(cycle)")
            self.capture(app, "window-\(backend)-cycle\(cycle)-dismissed")
        }
        self.waitForState(app, "value CONTAINS %@", ["persistedDraft=true"])
        // Tap the production panel's send control; the host sends into real Postbox with no server.
        let send = app.buttons["lifecycle.send"]
        XCTAssertTrue(send.isHittable)
        send.press(forDuration: 0.2)
        self.waitForState(app, "value CONTAINS %@ AND value CONTAINS %@ AND value CONTAINS %@", ["queued=1", "completed=1", "persistedDraft=false"])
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
        self.waitForState(app, "value CONTAINS %@", ["persistedDraft=false"])
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        app.typeText("NewDraft")
        self.waitForState(app, "value CONTAINS %@", ["text=NewDraft"])
        XCTAssertLessThan(editor.frame.maxY, keyboard.frame.minY + 2)
        self.capture(app, "window-\(backend)-returned-new-draft")
    }

    @MainActor
    func testLegacyWindowKeyboardAndDelayedSend() { self.exercise(engine: false) }
    @MainActor
    func testEngineWindowKeyboardAndDelayedSend() { self.exercise(engine: true) }
}
