import XCTest

final class LocalSettingsUITests: XCTestCase {
    func testProductionMenuAndLivePersistedGhostModeInBothLanguagesAndThemes() {
        self.continueAfterFailure = false
        let app = XCUIApplication()
        print("VISUAL INVARIANT: production parent has Local Privacy first, above Blocked Users without scrolling, with and without optional rows. Native push/pop keeps rows together without clipping or duplicates. All six privacy switches are visible, independent and persist per account. EN/ZH and light/dark labels fit; long footers scroll without clipping. Account-backed destinations and peer selection are not claimed as tested.")
        for (languageIndex, language) in ["en", "zh-Hans"].enumerated() {
            for (themeIndex, theme) in ["light", "dark"].enumerated() {
                let optionalRows = themeIndex == 1
                let prefix = "\(language)-\(theme)-optional-\(optionalRows)"
                let account = 900000001 + languageIndex * 10 + themeIndex
                let localTitle = language == "en" ? "Local Privacy" : "本机隐私"
                let protectionTitles = language == "en"
                    ? ["Suppress Online", "Force Offline", "Hide Read Receipts", "Hide Typing Activity", "Hide Story Views", "Delay Sends 10–20 Seconds"]
                    : ["不报告在线", "主动下线", "不标记消息已读", "不发送输入状态", "不标记动态已读", "延迟发送 10–20 秒"]
                let ghostTitle = protectionTitles[0]

                self.launch(app, language: language, theme: theme, account: account, optionalRows: optionalRows)
                self.assertFirstParentRow(app, title: localTitle)
                self.capture(app, name: "\(prefix)-parent-first-row")
                self.openLocalPrivacy(app, title: localTitle, ghostTitle: ghostTitle)
                for title in protectionTitles {
                    let control = app.buttons[title]
                    XCTAssertTrue(control.isHittable, "All six protections must fit before scrolling")
                    XCTAssertEqual(control.value as? String, "Off")
                }
                self.capture(app, name: "\(prefix)-ghost-off")
                for (index, title) in protectionTitles.enumerated() {
                    self.toggle(app.buttons[title], to: "On")
                    for untouchedTitle in protectionTitles.dropFirst(index + 1) {
                        XCTAssertEqual(app.buttons[untouchedTitle].value as? String, "Off", "Controls must be independent")
                    }
                }
                self.capture(app, name: "\(prefix)-ghost-on-live")

                app.buttons["Back"].tap()
                self.assertFirstParentRow(app, title: localTitle)
                self.openLocalPrivacy(app, title: localTitle, ghostTitle: ghostTitle)
                for title in protectionTitles { XCTAssertEqual(app.buttons[title].value as? String, "On") }
                self.capture(app, name: "\(prefix)-reopened-on")
                // Persistence is independent of presentation; exercise it once, then cover
                // each remaining language/theme with live on/off and real push/pop only.
                let checkPersistence = languageIndex == 0 && themeIndex == 0
                if checkPersistence {
                    app.terminate()
                    self.launch(app, language: language, theme: theme, account: account, optionalRows: optionalRows)
                    self.openLocalPrivacy(app, title: localTitle, ghostTitle: ghostTitle)
                    for title in protectionTitles { XCTAssertEqual(app.buttons[title].value as? String, "On", "On must survive process relaunch") }
                    self.capture(app, name: "\(prefix)-relaunched-on")
                    app.terminate()

                    self.launch(app, language: language, theme: theme, account: account + 1000, optionalRows: optionalRows)
                    self.openLocalPrivacy(app, title: localTitle, ghostTitle: ghostTitle)
                    for title in protectionTitles { XCTAssertEqual(app.buttons[title].value as? String, "Off", "A different account must remain at the default") }
                    self.capture(app, name: "\(prefix)-other-account-off")
                    app.terminate()

                    self.launch(app, language: language, theme: theme, account: account, optionalRows: optionalRows)
                    self.openLocalPrivacy(app, title: localTitle, ghostTitle: ghostTitle)
                    for title in protectionTitles { XCTAssertEqual(app.buttons[title].value as? String, "On") }
                }
                for title in protectionTitles { self.toggle(app.buttons[title], to: "Off") }
                self.capture(app, name: "\(prefix)-ghost-off-live")
                if checkPersistence {
                    app.terminate()
                    self.launch(app, language: language, theme: theme, account: account, optionalRows: optionalRows)
                    self.openLocalPrivacy(app, title: localTitle, ghostTitle: ghostTitle)
                    for title in protectionTitles { XCTAssertEqual(app.buttons[title].value as? String, "Off", "Off must survive process relaunch") }
                    self.capture(app, name: "\(prefix)-relaunched-off")
                }
                app.swipeUp()
                app.swipeUp()
                self.capture(app, name: "\(prefix)-other-local-settings")
                app.terminate()
            }
        }
    }

    private func launch(_ app: XCUIApplication, language: String, theme: String, account: Int, optionalRows: Bool) {
        app.launchArguments = ["-language", language, "-theme", theme, "-account", String(account), "-optional-rows", optionalRows ? "yes" : "no"]
        app.launch()
    }

    private func assertFirstParentRow(_ app: XCUIApplication, title: String) {
        let local = app.buttons[title]
        let blocked = app.buttons["Blocked Users"]
        XCTAssertTrue(local.waitForExistence(timeout: 15))
        XCTAssertTrue(local.isHittable, "Local Privacy must be available before any scroll")
        XCTAssertTrue(blocked.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: title).count, 1, "No duplicate old Local Privacy entry")
        XCTAssertLessThanOrEqual(local.frame.maxY, blocked.frame.minY)
        let contentButtons = app.buttons.allElementsBoundByIndex.filter {
            $0.isHittable && $0.frame.minY >= local.frame.minY && $0.frame.width > app.frame.width * 0.5
        }
        XCTAssertEqual(contentButtons.min(by: { $0.frame.minY < $1.frame.minY })?.label, title)
    }

    private func openLocalPrivacy(_ app: XCUIApplication, title: String, ghostTitle: String) {
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 15))
        app.buttons[title].tap()
        let ghost = app.buttons[ghostTitle]
        XCTAssertTrue(ghost.waitForExistence(timeout: 10))
        XCTAssertTrue(ghost.isHittable, "The first switch must be visible without scrolling")
        XCTAssertGreaterThan(ghost.frame.width, 100)
    }

    private func toggle(_ control: XCUIElement, to value: String) {
        XCTAssertNotEqual(control.value as? String, value)
        // The accessibility row is a button; its label area does not operate the native UISwitch.
        let coordinate = control.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.5))
            .withOffset(CGVector(dx: -40.0, dy: 0.0))
        print("LOCAL_SETTINGS_TAP frame=\(control.frame) point=\(coordinate.screenPoint) target=\(value)")
        print(control.debugDescription)
        // Short synthetic taps can be ignored even by a standalone iOS 27 UISwitch.
        // Use one stationary 200ms press; failed inputs must not be retried.
        coordinate.press(forDuration: 0.2)
        print("LOCAL_SETTINGS_AFTER_TAP \(control.debugDescription)")
        self.capture(XCUIApplication(), name: "\(control.label)-to-\(value)")
        let changed = NSPredicate(format: "value == %@", value)
        expectation(for: changed, evaluatedWith: control)
        waitForExpectations(timeout: 3)
        XCTAssertEqual(control.value as? String, value)
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("LOCAL_SETTINGS_CAPTURE \(Date().timeIntervalSince1970) \(name)")
    }
}
