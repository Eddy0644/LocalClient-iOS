import XCTest

final class InputProbeTests: XCTestCase {
    func testStationaryNativeInput() {
        self.continueAfterFailure = true
        let inputs: [(String, CGFloat, TimeInterval?)] = [
            ("edge-tap", -40, nil),
            ("edge-100ms", -40, 0.1),
            ("center-100ms", -46.5, 0.1),
            ("thumb-100ms", -57.5, 0.1),
            ("track-100ms", -26, 0.1),
            ("edge-200ms", -40, 0.2)
        ]
        for topology in ["plain", "detached-pan"] {
            for theme in ["light", "dark"] {
                for (name, offset, duration) in inputs {
                    let label = "\(topology)-\(theme)-\(name)"
                    let app = XCUIApplication()
                    app.launchArguments = [topology, theme, name]
                    app.launch()
                    let row = app.buttons["Probe Switch"]
                    XCTAssertTrue(row.waitForExistence(timeout: 10), label)
                    guard row.exists else { return }
                    XCTAssertEqual(row.value as? String, "Off", label)
                    let point = row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: offset, dy: 0))
                    print("PROBE_INPUT \(label) frame=\(row.frame) point=\(point.screenPoint)")
                    if let duration = duration {
                        point.press(forDuration: duration)
                    } else {
                        point.tap()
                    }
                    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "On 1"), object: app.staticTexts["state"])
                    let result = XCTWaiter.wait(for: [changed], timeout: 3)
                    let state = app.staticTexts["state"].label
                    print("PROBE_RESULT \(label) result=\(result.rawValue) state=\(state)")
                    XCTAssertEqual(result, .completed, label)
                    let attachment = XCTAttachment(screenshot: app.screenshot())
                    attachment.name = label
                    attachment.lifetime = .keepAlways
                    add(attachment)
                    app.terminate()
                }
            }
        }
    }
}
