import Foundation
import XCTest
import Postbox
import SwiftSignalKit
import TelegramApi
@testable import TelegramCore

/// Real presence managers and real Network requests; only the server is scripted.
final class AccountPresenceManagerTests: XCTestCase {
    private static let statusMethod = "account.updateStatus"
    private let accountId = StateSyncFixture.accountPeerId
    private let otherAccountId = StateSyncFixture.userPeerId(1001)
    private var fixture: StateSyncFixture!
    private var server: ScriptedServer!
    private var network: Network!
    private var otherServer: ScriptedServer?
    private var otherNetwork: Network?
    private var defaults: UserDefaults!
    private var suite: String!
    private var settings: LocalPrivacySettings!
    private var foreground: ValuePromise<Bool>!
    private var queue: Queue!
    private var managers: [AccountPresenceManager] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.fixture = try StateSyncFixture(name: "account-presence")
        self.suite = "AccountPresenceManagerTests.\(UUID().uuidString)"
        self.defaults = try XCTUnwrap(UserDefaults(suiteName: self.suite))
        self.settings = LocalPrivacySettings(defaults: self.defaults)
        self.foreground = ValuePromise(false, ignoreRepeated: true)
        self.queue = Queue(name: "AccountPresenceManagerTests.presence")
        self.server = ScriptedServer()
        self.server.always(Self.statusMethod) { _ in .result(Api.Bool.boolTrue) }
        self.network = Network.makeForTesting(engine: self.server, basePath: self.fixture.basePath + "/network", encryptionProvider: UnusedEncryptionProvider())
        self.network.shouldKeepConnection.set(.single(true))
    }

    override func tearDown() {
        self.managers.removeAll()
        self.queue?.sync {}
        self.server?.flush()
        self.otherServer?.flush()
        self.server?.dropHeld()
        self.otherServer?.dropHeld()
        self.otherNetwork = nil
        self.network = nil
        self.otherServer = nil
        self.server = nil
        if let fixture = self.fixture { XCTAssertTrue(fixture.close()) }
        self.fixture = nil
        if let defaults = self.defaults, let suite = self.suite {
            defaults.removePersistentDomain(forName: suite)
        }
        self.settings = nil
        self.defaults = nil
        self.foreground = nil
        self.queue = nil
        super.tearDown()
    }

    private func startManager(accountPeerId: PeerId? = nil, network: Network? = nil, onlineRefreshInterval: Double = 30.0, automaticOfflineDelay: Double = 0.05) {
        self.managers.append(AccountPresenceManager(accountPeerId: accountPeerId ?? self.accountId, shouldKeepOnlinePresence: self.foreground.get(), network: network ?? self.network, settings: self.settings, queue: self.queue, onlineRefreshInterval: onlineRefreshInterval, automaticOfflineDelay: automaticOfflineDelay))
        self.drain()
    }

    private func drain() {
        self.queue.sync {}
        self.server.flush()
        self.otherServer?.flush()
        self.queue.sync {}
    }

    private func setGhostMode(_ value: Bool, accountPeerId: PeerId? = nil) {
        self.settings.update(accountPeerId: accountPeerId ?? self.accountId) { $0.ghostMode = value }
        self.drain()
    }

    private func setForeground(_ value: Bool) {
        self.foreground.set(value)
        self.drain()
    }

    private func assertStatuses(_ offline: [Bool], server: ScriptedServer? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let server = server ?? self.server!
        let requests = server.requests.filter { $0.name == Self.statusMethod }
        XCTAssertEqual(requests.map { $0.payload }, offline.map { Api.functions.account.updateStatus(offline: $0 ? .boolTrue : .boolFalse).1.makeData() }, file: file, line: line)
        XCTAssertTrue(server.unscripted.isEmpty, file: file, line: line)
    }

    func testPersistedGhostModeSkipsInitialOnlineAndPreservesTypingTraffic() {
        self.settings.update(accountPeerId: self.accountId) { $0.ghostMode = true }
        self.settings = LocalPrivacySettings(defaults: self.defaults)
        self.foreground.set(true)
        self.startManager()
        self.assertStatuses([])

        let typing = Api.functions.messages.setTyping(flags: 0, peer: .inputPeerSelf, topMsgId: nil, action: .sendMessageTypingAction)
        self.server.on("messages.setTyping", .result(Api.Bool.boolTrue))
        let result = self.fixture.wait(self.network.request(typing)
        |> map { value -> Bool in
            if case .boolTrue = value { return true }
            return false
        }
        |> `catch` { _ -> Signal<Bool, NoError> in .single(false) }, timeout: 1.0)
        XCTAssertEqual(result, true)
        XCTAssertEqual(self.server.requestNames, ["messages.setTyping"])
        XCTAssertEqual(self.server.requests.first?.payload, typing.1.makeData())
        self.assertStatuses([])
    }

    func testLiveGhostModeToggleGoesOfflineAndResumesForegroundPresence() {
        self.foreground.set(true)
        self.startManager()
        self.assertStatuses([false])

        self.setGhostMode(true)
        self.assertStatuses([false, true])
        XCTAssertEqual(self.fixture.wait(self.foreground.get(), timeout: 1.0), true)
        self.settings.update(accountPeerId: self.accountId) {
            $0.hideOwnPremium = true
            $0.hideWhen = true
        }
        self.drain()
        self.assertStatuses([false, true])

        self.setGhostMode(false)
        self.assertStatuses([false, true, false])
        self.setForeground(false)
        self.assertStatuses([false, true, false, true])
    }

    func testForegroundAndBackgroundTransitionsRespectOnlyCurrentGhostMode() {
        self.startManager()
        self.assertStatuses([])
        self.setForeground(true)
        self.setForeground(false)
        self.assertStatuses([false, true])

        self.setGhostMode(true)
        self.setGhostMode(false)
        self.assertStatuses([false, true])
        self.setGhostMode(true)
        self.setForeground(true)
        self.setForeground(false)
        self.assertStatuses([false, true])
        self.setGhostMode(false)
        self.assertStatuses([false, true])

        self.setForeground(true)
        self.setForeground(false)
        self.assertStatuses([false, true, false, true])
    }

    func testGhostModeSignalsAreAccountIsolated() {
        let otherServer = ScriptedServer()
        self.otherServer = otherServer
        otherServer.always(Self.statusMethod) { _ in .result(Api.Bool.boolTrue) }
        let otherNetwork = Network.makeForTesting(engine: otherServer, basePath: self.fixture.basePath + "/other-network", encryptionProvider: UnusedEncryptionProvider())
        self.otherNetwork = otherNetwork
        otherNetwork.shouldKeepConnection.set(.single(true))
        self.foreground.set(true)
        self.startManager()
        self.startManager(accountPeerId: self.otherAccountId, network: otherNetwork)
        self.setGhostMode(true)
        self.assertStatuses([false, true])
        self.assertStatuses([false], server: otherServer)

        self.setGhostMode(true, accountPeerId: self.otherAccountId)
        self.setGhostMode(false)
        self.assertStatuses([false, true, false])
        self.assertStatuses([false, true], server: otherServer)

        self.setForeground(false)
        self.setGhostMode(false, accountPeerId: self.otherAccountId)
        self.assertStatuses([false, true, false, true])
        self.assertStatuses([false, true], server: otherServer)
    }

    func testEnablingGhostModeCancelsPendingInitialOnlineRequest() {
        self.server.on(Self.statusMethod, .hold)
        self.foreground.set(true)
        self.startManager()
        self.assertStatuses([false])
        XCTAssertEqual(self.server.heldNames, [Self.statusMethod])

        self.setGhostMode(true)
        self.assertStatuses([false, true])
        XCTAssertEqual(self.server.cancelled, [0])
        XCTAssertTrue(self.server.heldNames.isEmpty)
        XCTAssertFalse(self.server.release(Self.statusMethod, with: .result(Api.Bool.boolTrue)))
    }

    func testEnablingGhostModeCancelsPendingHeartbeatAndStopsRefreshTimer() {
        self.server.on(Self.statusMethod, .result(Api.Bool.boolTrue))
        self.server.on(Self.statusMethod, .hold)
        self.server.answerBeforeCallerContinues(Self.statusMethod, after: {})
        let settings = self.settings!
        let accountId = self.accountId
        // The second (heartbeat) request is held before its add returns. Its setting update
        // queues the offline transition behind that add, deterministically cancelling it.
        self.server.answerBeforeCallerContinues(Self.statusMethod, after: {
            settings.update(accountPeerId: accountId) { $0.ghostMode = true }
        })
        self.foreground.set(true)
        self.startManager(onlineRefreshInterval: 0.05)
        XCTAssertTrue(self.server.waitForRequest(Self.statusMethod, count: 3, timeout: 1.0))
        self.drain()
        self.assertStatuses([false, false, true])
        XCTAssertEqual(self.server.cancelled, [1])
        XCTAssertTrue(self.server.heldNames.isEmpty)
        XCTAssertFalse(self.server.waitForRequest(Self.statusMethod, count: 4, timeout: 0.15), "an online refresh survived Ghost Mode")

        self.setGhostMode(false)
        XCTAssertTrue(self.server.waitForRequest(Self.statusMethod, count: 5, timeout: 1.0), "foreground online heartbeat did not resume")
        let resumed = self.server.requests.dropFirst(3)
        XCTAssertGreaterThanOrEqual(resumed.count, 2)
        XCTAssertTrue(resumed.allSatisfy { $0.payload == Api.functions.account.updateStatus(offline: .boolFalse).1.makeData() })
        self.setForeground(false)
        let count = self.server.requests.count
        XCTAssertEqual(self.server.requests.last?.payload, Api.functions.account.updateStatus(offline: .boolTrue).1.makeData())
        XCTAssertFalse(self.server.waitForRequest(Self.statusMethod, count: count + 1, timeout: 0.15), "background kept refreshing online presence")
    }

    func testAutomaticOfflineOnColdLaunchAndAfterRealActivityWithoutIdleHeartbeat() {
        self.settings.update(accountPeerId: self.accountId) {
            $0.ghostMode = true
            $0.forceOffline = true
        }
        self.foreground.set(true)
        self.startManager()
        self.assertStatuses([true])
        self.server.on("messages.setTyping", .result(Api.Bool.boolTrue))
        let result = self.fixture.wait(self.network.request(Api.functions.messages.setTyping(flags: 0, peer: .inputPeerSelf, topMsgId: nil, action: .sendMessageTypingAction))
        |> map { _ in true }
        |> `catch` { _ -> Signal<Bool, NoError> in .single(false) }, timeout: 1.0)
        XCTAssertEqual(result, true)
        XCTAssertTrue(self.server.waitForRequest(Self.statusMethod, count: 2, timeout: 1.0))
        self.drain()
        self.assertStatuses([true, true])
        XCTAssertFalse(self.server.waitForRequest(Self.statusMethod, count: 3, timeout: 0.15))
    }

    func testOwnOnlineUpdateGoesOfflineButOtherPeersDoNotTriggerIt() {
        self.settings.update(accountPeerId: self.accountId) {
            $0.ghostMode = true
            $0.forceOffline = true
        }
        self.startManager()
        let service = UpdateMessageService(peerId: self.accountId, ignoresShortSentMessages: false, onlineActivity: self.network.accountPresenceActivity)
        let now = self.network.getApproximateRemoteTimestamp()
        service.addUpdates(.updateShort(.init(update: .updateUserStatus(.init(userId: self.otherAccountId.id._internalGetInt64Value(), status: .userStatusOnline(.init(expires: now + 60)))), date: now)))
        XCTAssertFalse(self.server.waitForRequest(Self.statusMethod, count: 2, timeout: 0.15))
        service.addUpdates(.updateShort(.init(update: .updateUserStatus(.init(userId: self.accountId.id._internalGetInt64Value(), status: .userStatusOnline(.init(expires: now + 60)))), date: now)))
        XCTAssertTrue(self.server.waitForRequest(Self.statusMethod, count: 2, timeout: 1.0))
        self.drain()
        self.assertStatuses([true, true])
    }

    func testDisablingAutomaticOfflineCancelsPendingActionAndRemainsAccountLocal() {
        self.settings.update(accountPeerId: self.accountId) { $0.forceOffline = true }
        self.startManager(automaticOfflineDelay: 0.1)
        self.network.accountPresenceActivity.putNext(())
        self.drain()
        self.settings.update(accountPeerId: self.accountId) { $0.forceOffline = false }
        self.drain()
        XCTAssertFalse(self.server.waitForRequest(Self.statusMethod, count: 2, timeout: 0.2))
        self.settings.update(accountPeerId: self.otherAccountId) { $0.forceOffline = true }
        self.network.accountPresenceActivity.putNext(())
        self.drain()
        XCTAssertFalse(self.server.waitForRequest(Self.statusMethod, count: 2, timeout: 0.2))
        self.assertStatuses([true])
    }
}
