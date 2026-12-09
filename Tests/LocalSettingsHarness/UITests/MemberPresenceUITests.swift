import XCTest

final class MemberPresenceUITests: XCTestCase {
    func testProductionMemberSurfacesAndProfileHeaderUpdateExpireAndRenewInPlace() {
        self.continueAfterFailure = false
        print("VISUAL INVARIANT: the production group members pane/search and production profile-header item stay visible throughout. A dated activity changes both statuses to online in place, the unmodified native deadline returns both to recently without navigation or scroll, and the next activity changes both to online again. Names, avatars, row/header bounds and stationary peer never shift, duplicate, clip or flash. This is basic-group and profile-header proof, not a full-profile or authenticated-supergroup claim.")
        let app = XCUIApplication()
        for surface in ["pane", "search"] {
            for approximation in ["native", "selected"] {
                for theme in ["light", "dark"] {
                    let prefix = "member-presence-\(surface)-\(approximation)-\(theme)"
                    app.launchArguments = ["-proof", "member-presence", "-surface", surface, "-approximation", approximation, "-theme", theme, "-AppleLanguages", "(en)"]
                    app.launch()
                    let member = app.buttons["Activity Peer"]
                    let profileHeader = app.staticTexts["Activity Peer"]
                    XCTAssertTrue(member.waitForExistence(timeout: 15), "the production member surface must load")
                    XCTAssertTrue(profileHeader.waitForExistence(timeout: 5), "the production profile-header item must load")
                    self.waitForStatus("last seen recently", on: [member, profileHeader], timeout: 5)
                    let memberFrame = member.frame
                    let profileFrame = profileHeader.frame
                    self.capture(app, name: "\(prefix)-initial-recently")

                    app.buttons["member-presence.activity"].tap()
                    self.waitForStatus("online", on: [member, profileHeader], timeout: 2)
                    self.assertStableFrames(member: member, profile: profileHeader, memberFrame: memberFrame, profileFrame: profileFrame)
                    self.capture(app, name: "\(prefix)-dated-activity-online")

                    self.waitForStatus("last seen recently", on: [member, profileHeader], timeout: 9)
                    self.assertStableFrames(member: member, profile: profileHeader, memberFrame: memberFrame, profileFrame: profileFrame)
                    self.capture(app, name: "\(prefix)-native-expiry-recently")

                    app.buttons["member-presence.renew"].tap()
                    self.waitForStatus("online", on: [member, profileHeader], timeout: 3)
                    self.assertStableFrames(member: member, profile: profileHeader, memberFrame: memberFrame, profileFrame: profileFrame)
                    self.capture(app, name: "\(prefix)-next-activity-online")
                    if surface == "pane" {
                        XCTAssertEqual(app.buttons["Stationary Peer"].value as? String, "last seen recently")
                    }
                    app.terminate()
                }
            }
        }
    }

    private func waitForStatus(_ status: String, on elements: [XCUIElement], timeout: TimeInterval) {
        let expectations = elements.map { element in
            return self.expectation(for: NSPredicate(format: "value == %@", status), evaluatedWith: element)
        }
        self.wait(for: expectations, timeout: timeout)
    }

    private func assertStableFrames(member: XCUIElement, profile: XCUIElement, memberFrame: CGRect, profileFrame: CGRect) {
        XCTAssertEqual(member.frame, memberFrame, "a status-only update must not move or resize the member row")
        XCTAssertEqual(profile.frame, profileFrame, "a status-only update must not move or resize the profile header")
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
        print("LOCAL_SETTINGS_CAPTURE \(Date().timeIntervalSince1970) \(name)")
    }
}
