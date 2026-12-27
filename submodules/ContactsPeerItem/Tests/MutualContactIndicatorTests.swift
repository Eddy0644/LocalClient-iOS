import XCTest
import UIKit
import TelegramCore
@testable import ContactsPeerItem

final class MutualContactIndicatorTests: XCTestCase {
    private func peer(flags: UserInfoFlags) -> EnginePeer {
        let id = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(990007001))
        return .user(TelegramUser(id: id, accessHash: nil, firstName: "Long Contact Name", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: flags, emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil))
    }

    private func layout(peer: ContactsPeerItemPeer, display: Bool = true, rightInset: CGFloat = 0.0, selection: ContactsPeerItemSelection = .none, selectionPosition: ContactsPeerItemSelectionPosition = .right) -> ContactMutualContactIndicatorLayout? {
        return ContactMutualContactIndicatorLayout(peer: peer, display: display, rightInset: rightInset, selection: selection, selectionPosition: selectionPosition)
    }

    func testUsesOnlyTheServerMutualContactFlag() {
        let mutual = self.peer(flags: [.mutualContact])
        XCTAssertNotNil(self.layout(peer: .peer(peer: mutual, chatPeer: mutual)))

        let otherFlags = self.peer(flags: [.isPremium, .isCloseFriend, .isVerified])
        XCTAssertNil(self.layout(peer: .peer(peer: otherFlags, chatPeer: otherFlags)))
    }

    func testDoesNotChangeRowsOutsideTheContactsTab() {
        let mutual = self.peer(flags: [.mutualContact])
        XCTAssertNil(self.layout(peer: .peer(peer: mutual, chatPeer: mutual), display: false))
    }

    func testDoesNotInferMutualContactFromAChatOrThreadPeer() {
        let mutual = self.peer(flags: [.mutualContact])
        XCTAssertNil(self.layout(peer: .peer(peer: nil, chatPeer: mutual)))
        XCTAssertNil(self.layout(peer: .thread(peer: mutual, title: "Thread", icon: nil, color: 0)))
    }

    func testLosingTheFlagRemovesTheIndicatorAndItsReservedGeometry() {
        let mutual = self.peer(flags: [.mutualContact, .isCloseFriend])
        XCTAssertNotNil(self.layout(peer: .peer(peer: mutual, chatPeer: mutual)))
        guard case let .user(user) = mutual else {
            return XCTFail("Expected a user")
        }
        let updated = EnginePeer.user(user.withUpdatedFlags([.isCloseFriend]))
        XCTAssertNil(self.layout(peer: .peer(peer: updated, chatPeer: updated)))
    }

    func testReservesSpaceFromLongNamesAndTrailingAccessories() throws {
        let peer = self.peer(flags: [.mutualContact])
        let layout = try XCTUnwrap(self.layout(peer: .peer(peer: peer, chatPeer: peer)))
        let size = CGSize(width: 320.0, height: 56.0)
        let frame = layout.frame(contentSize: size)

        let textRightEdge = size.width - 10.0 - layout.reservedWidth
        XCTAssertLessThan(textRightEdge, frame.minX)
        // The rightmost existing accessory (an unread badge) ends 6pt from the row's edge.
        let accessoryRightEdge = size.width - 6.0 - layout.accessoryOffset
        XCTAssertLessThan(accessoryRightEdge, frame.minX)
        XCTAssertEqual(frame.midY, size.height / 2.0)
    }

    func testRightSelectionAndDuoSafeInsetLeaveTheIndicatorInsideTheContentBand() throws {
        let peer = self.peer(flags: [.mutualContact])
        let itemPeer = ContactsPeerItemPeer.peer(peer: peer, chatPeer: peer)
        let rightInset: CGFloat = 84.0
        let size = CGSize(width: 466.0, height: 56.0)
        let layout = try XCTUnwrap(self.layout(peer: itemPeer, rightInset: rightInset, selection: .selectable(selected: false)))
        let selectedLayout = try XCTUnwrap(self.layout(peer: itemPeer, rightInset: rightInset, selection: .selectable(selected: true)))
        let frame = layout.frame(contentSize: size)
        let selectionLeftEdge = size.width - rightInset - 17.0 - 22.0
        XCTAssertLessThan(frame.maxX, selectionLeftEdge)
        XCTAssertEqual(frame, selectedLayout.frame(contentSize: size))

        let phoneLayout = try XCTUnwrap(self.layout(peer: itemPeer, selection: .selectable(selected: false)))
        XCTAssertEqual(frame, phoneLayout.frame(contentSize: CGSize(width: size.width - rightInset, height: size.height)))
    }

    func testLeftSelectionDoesNotPullTheTrailingIndicatorIntoTheName() throws {
        let peer = self.peer(flags: [.mutualContact])
        let itemPeer = ContactsPeerItemPeer.peer(peer: peer, chatPeer: peer)
        let plain = try XCTUnwrap(self.layout(peer: itemPeer))
        let selected = try XCTUnwrap(self.layout(peer: itemPeer, selection: .selectable(selected: true), selectionPosition: .left))
        let size = CGSize(width: 320.0, height: 56.0)
        XCTAssertEqual(plain.frame(contentSize: size), selected.frame(contentSize: size))
        XCTAssertEqual(plain.accessoryOffset, selected.accessoryOffset)
    }
}
