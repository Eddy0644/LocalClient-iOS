import XCTest
import AccountContext
import SwiftSignalKit
@testable import ChatControllerInteraction

final class ChatSendMessageSendNowAvailabilityTests: XCTestCase {
    func testOrdinaryComposerOnlyOffersSendNowWhileAutomaticDelayIsEnabled() {
        let subjects: [ChatControllerSubject?] = [nil, .message(id: .timestamp(100), highlight: nil, timecode: nil, setupReply: false), .pinnedMessages(id: nil)]
        for subject in subjects {
            XCTAssertTrue(chatSendMessageSendNowAvailable(automaticSchedulingEnabled: true, subject: subject, isEditing: false, isSuggestingPost: false))
            XCTAssertFalse(chatSendMessageSendNowAvailable(automaticSchedulingEnabled: false, subject: subject, isEditing: false, isSuggestingPost: false))
        }
    }

    func testScheduledAndForwardPreviewMenusDoNotAcquireASecondHiddenSendAction() {
        let forwardOptions = ChatControllerSubject.MessageOptionsInfo.Forward(options: .single(.init(hideNames: false, hideCaptions: false)))
        let subjects: [ChatControllerSubject] = [.scheduledMessages, .messageOptions(peerIds: [], ids: [], info: .forward(forwardOptions))]
        for subject in subjects {
            XCTAssertFalse(chatSendMessageSendNowAvailable(automaticSchedulingEnabled: true, subject: subject, isEditing: false, isSuggestingPost: false))
        }
    }

    func testEditingAndPostSuggestionsDoNotOfferSendNow() {
        XCTAssertFalse(chatSendMessageSendNowAvailable(automaticSchedulingEnabled: true, subject: nil, isEditing: true, isSuggestingPost: false))
        XCTAssertFalse(chatSendMessageSendNowAvailable(automaticSchedulingEnabled: true, subject: nil, isEditing: false, isSuggestingPost: true))
    }
}
