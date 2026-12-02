import XCTest

final class LocalSettingsUITests: XCTestCase {
    func testNativePagesInBothLanguagesAndThemes() {
        self.continueAfterFailure = false
        let app = XCUIApplication()
        for language in ["en", "zh-Hans"] {
            for theme in ["light", "dark"] {
                for page in ["ghost", "privacy"] {
                    app.launchArguments = ["-language", language, "-theme", theme, "-page", page]
                    app.launch()
                    let chinese = language == "zh-Hans"
                    let labels = page == "ghost"
                        ? (chinese ? ["不发送消息已读回执", "不发送动态已读回执", "不发送在线状态", "不发送正在输入状态", "自动转为离线"] : ["Don’t Read Messages", "Don’t Read Stories", "Don’t Send Online", "Don’t Send Typing", "Go Offline Automatically"])
                        : (chinese ? ["隐藏本账户 Premium", "隐藏“when?”提示"] : ["Hide My Premium", "Hide “when?” Hint"])
                    XCTAssertTrue(app.buttons[labels[0]].waitForExistence(timeout: 15))
                    self.capture(app, name: "\(page)-\(language)-\(theme)-top")
                    for label in labels {
                        let control = app.buttons[label]
                        for _ in 0 ..< 5 where !control.isHittable { app.swipeUp() }
                        XCTAssertTrue(control.isHittable, label)
                        let previous = control.value as? String
                        XCTAssertNotNil(previous, label)
                        // The labelled accessibility row passes touches through; only the trailing UISwitch toggles.
                        control.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.5))
                            .withOffset(CGVector(dx: -40.0, dy: 0.0)).tap()
                        let changed = NSPredicate { _, _ in
                            guard let current = control.value as? String else { return false }
                            return current != previous
                        }
                        expectation(for: changed, evaluatedWith: control)
                        waitForExpectations(timeout: 3)
                    }
                    self.capture(app, name: "\(page)-\(language)-\(theme)-bottom")
                    if page == "ghost" {
                        for _ in 0 ..< 5 { app.swipeDown() }
                        let prefix = chinese ? "已开启 5/5" : "5/5 Enabled"
                        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch.waitForExistence(timeout: 3))
                    }
                    app.terminate()
                }
            }
        }
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
