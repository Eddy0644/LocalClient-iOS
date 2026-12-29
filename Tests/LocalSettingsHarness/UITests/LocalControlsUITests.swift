import XCTest

final class LocalControlsUITests: XCTestCase {
    @MainActor
    func testRepeatedChatsTapsAndAccountPresentation() {
        self.continueAfterFailure = false
        for chinese in [false, true] {
            let language = chinese ? "zh-Hans" : "en"
            let theme = chinese ? "dark" : "light"
            let app = XCUIApplication()
            app.launchArguments = ["-proof", "controls", "-language", language, "-theme", theme, "-AppleLanguages", "(en)"]
            app.launch()
            let chats = app.buttons["Chats tab"]
            let contacts = app.buttons["Contacts tab"]
            let delay = app.buttons[chinese ? "延迟发送 10–20 秒" : "Delay Sends 10–20 Seconds"]
            let local = app.buttons[chinese ? "本地 Premium" : "Local Premium"]
            let hidden = app.buttons[chinese ? "隐藏本账户 Premium" : "Hide My Premium"]
            let stories = app.buttons[chinese ? "隐藏 Stories" : "Hide Stories"]
            let level = app.buttons[chinese ? "隐藏他人资料页等级" : "Hide Others’ Profile Levels"]
            let hideBalance = app.buttons[chinese ? "隐藏他人资料页 Money 余额" : "Hide Others’ Money Balances"]
            let balance = app.buttons["peerInfo.walletBalance"]
            let approximate = app.buttons[chinese ? "模糊在线时间" : "Approximate Last Seen"]
            let sendNow = app.buttons[chinese ? "立即发送" : "Send Now"]
            let mutualLabel = chinese ? "双向联系人" : "Mutual contact"
            let mutual = app.buttons["Mutual peer"]
            let rating = app.buttons["Rating"]
            let send = app.buttons["controls.send"]
            let mode = app.segmentedControls["controls.stories"]
            XCTAssertTrue(chats.waitForExistence(timeout: 20))
            XCTAssertTrue(mode.waitForExistence(timeout: 5))
            self.capture(app, "\(theme)-expanded")
            mode.buttons["Collapsed"].tap()
            self.capture(app, "\(theme)-collapsed")
            mode.buttons["Archive"].tap()
            self.capture(app, "\(theme)-archive")

            chats.tap(withNumberOfTaps: 4, numberOfTouches: 1)
            XCTAssertTrue(send.isHittable)
            XCTAssertFalse(delay.exists)
            contacts.tap()
            XCTAssertTrue(mutual.waitForExistence(timeout: 10))
            XCTAssertTrue(rating.waitForExistence(timeout: 5))
            XCTAssertTrue(balance.waitForExistence(timeout: 5))
            XCTAssertTrue(balance.label.contains("12"))
            XCTAssertTrue((mutual.value as? String)?.contains(mutualLabel) == true)
            XCTAssertFalse((app.buttons["One-way peer"].value as? String)?.contains(mutualLabel) == true)
            self.capture(app, "\(theme)-contacts-rating")
            mutual.tap()
            XCTAssertFalse((mutual.value as? String)?.contains(mutualLabel) == true)
            self.capture(app, "\(theme)-flag-removed")
            mutual.tap()
            XCTAssertTrue((mutual.value as? String)?.contains(mutualLabel) == true)
            chats.tap()
            XCTAssertTrue(send.waitForExistence(timeout: 5))
            send.press(forDuration: 0.7)
            XCTAssertTrue(app.buttons["Send Without Sound"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Schedule Message"].exists)
            XCTAssertFalse(sendNow.exists)
            self.capture(app, "\(theme)-menu-off")
            app.buttons["Send Without Sound"].tap()
            XCTAssertTrue(app.staticTexts["Selected: silently"].waitForExistence(timeout: 5))

            let counts = chinese ? [9, 10] : [5, 8]
            for (index, count) in counts.enumerated() {
                let enable = index == 0
                print("CONTROLS_BURST \(theme) taps=\(count)")
                chats.tap(withNumberOfTaps: count, numberOfTouches: 1)
                XCTAssertTrue(delay.waitForExistence(timeout: 10))
                self.capture(app, "\(theme)-opened-\(count)")
                self.toggle(delay, app: app, on: enable)
                if enable {
                    self.toggle(hidden, app: app, on: true)
                    self.toggle(local, app: app, on: true)
                    XCTAssertEqual(hidden.value as? String, "Off")
                } else {
                    self.toggle(local, app: app, on: false)
                    XCTAssertEqual(hidden.value as? String, "Off")
                }
                self.capture(app, "\(theme)-premium-\(count)")
                self.toggle(stories, app: app, on: enable)
                self.toggle(level, app: app, on: enable)
                self.toggle(hideBalance, app: app, on: enable)
                self.capture(app, "\(theme)-appearance-\(count)")
                self.toggle(approximate, app: app, on: !enable)
                self.capture(app, "\(theme)-approximation-\(count)")
                app.buttons["Back"].tap()
                XCTAssertTrue(chats.waitForExistence(timeout: 10), "One Back must return to Chats even after a longer burst")
                XCTAssertTrue(chats.isSelected)
                XCTAssertTrue(app.segmentedControls[enable ? "controls.noStories" : "controls.stories"].waitForExistence(timeout: 5))
                self.capture(app, "\(theme)-returned-\(count)")
                contacts.tap()
                XCTAssertTrue(mutual.waitForExistence(timeout: 5))
                XCTAssertEqual(rating.exists, !enable)
                XCTAssertEqual(balance.exists, !enable)
                XCTAssertTrue((mutual.value as? String)?.contains(mutualLabel) == true)
                self.capture(app, "\(theme)-profile-\(count)")
                chats.tap()
                XCTAssertTrue(send.waitForExistence(timeout: 5))
                send.press(forDuration: 0.7)
                XCTAssertTrue(app.buttons["Send Without Sound"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["Schedule Message"].exists)
                XCTAssertEqual(sendNow.exists, enable)
                self.capture(app, "\(theme)-menu-\(count)")
                if enable {
                    sendNow.tap()
                    XCTAssertTrue(app.staticTexts["Immediate action selected"].waitForExistence(timeout: 5))
                } else {
                    app.buttons["Schedule Message"].tap()
                    XCTAssertTrue(app.staticTexts["Schedule selected"].waitForExistence(timeout: 5))
                }
            }
            app.terminate()
        }
    }

    @MainActor
    private func toggle(_ row: XCUIElement, app: XCUIApplication, on: Bool) {
        for _ in 0 ..< 6 {
            if row.isHittable && row.frame.midY < app.frame.maxY - 44 { break }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.77))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.40))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(row.isHittable)
        XCTAssertEqual(row.value as? String, on ? "Off" : "On")
        row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -40, dy: 0)).press(forDuration: 0.2)
        let value = on ? "On" : "Off"
        self.expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: row)
        self.waitForExpectations(timeout: 5)
        XCTAssertEqual(row.value as? String, value)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        self.add(shot)
        print("LOCAL_SETTINGS_CAPTURE \(Date().timeIntervalSince1970) \(name)")
    }
}
