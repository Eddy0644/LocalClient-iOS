import Foundation
internal import TelegramApi
import Postbox
import SwiftSignalKit
import MtProtoKit

private typealias SignalKitTimer = SwiftSignalKit.Timer

/// Decisions about the next status packet, independent of UI presentation and timer scheduling.
struct AccountPresencePolicy {
    private(set) var shouldKeepOnline = false
    private(set) var preferences = GhostModePreferences()
    private var initialized = false

    var shouldSendOnline: Bool {
        return self.shouldKeepOnline && !self.preferences.dontSendOnline
    }

    mutating func update(shouldKeepOnline: Bool, preferences: GhostModePreferences) -> Bool? {
        let wasOnline = self.shouldSendOnline
        let previous = self.preferences
        self.shouldKeepOnline = shouldKeepOnline
        self.preferences = preferences
        if !self.initialized {
            self.initialized = true
            return self.shouldSendOnline ? true : (preferences.dontSendOnline ? false : nil)
        }
        if self.shouldSendOnline != wasOnline {
            return self.shouldSendOnline
        }
        if preferences.dontSendOnline && !previous.dontSendOnline {
            return false
        }
        if previous.goOfflineAutomatically && !preferences.goOfflineAutomatically && self.shouldSendOnline {
            return true
        }
        return nil
    }
}

private final class AccountPresenceManagerImpl {
    private let queue: Queue
    private let network: Network
    let isPerformingUpdate = ValuePromise<Bool>(false, ignoreRepeated: true)
    
    private var shouldKeepOnlinePresenceDisposable: Disposable?
    private var outgoingActivityDisposable: Disposable?
    private var ownPresenceDisposable: Disposable?
    private let currentRequestDisposable = MetaDisposable()
    private var onlineTimer: SignalKitTimer?
    private var offlineTimer: SignalKitTimer?
    private var policy = AccountPresencePolicy()
    private var needsOffline = false
    private var ownOnlineUntil: Int32 = 0

    init(queue: Queue, accountPeerId: PeerId, postbox: Postbox, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network) {
        self.queue = queue
        self.network = network

        self.outgoingActivityDisposable = (network.outgoingGhostModeActivity
        |> deliverOn(queue)).start(next: { [weak self] _ in
            self?.markMayBeOnline()
        })
        self.ownPresenceDisposable = (postbox.peerView(id: accountPeerId)
        |> map { view -> Int32 in
            // Read the server value, never the local "approximate presence" projection.
            if let presence = view.peerPresences[accountPeerId] as? TelegramUserPresence,
               case let .present(until) = presence.status {
                return until
            }
            return 0
        }
        |> distinctUntilChanged
        |> deliverOn(queue)).start(next: { [weak self] until in
            guard let self else { return }
            self.ownOnlineUntil = until
            if Double(until) > Date().timeIntervalSince1970 {
                self.markMayBeOnline()
            }
        })
        self.shouldKeepOnlinePresenceDisposable = (combineLatest(
            shouldKeepOnlinePresence |> distinctUntilChanged,
            GhostModeSettings.shared.signal(accountPeerId: accountPeerId)
        )
        |> deliverOn(queue)).start(next: { [weak self] keepOnline, preferences in
            guard let self else {
                return
            }
            let previous = self.policy.preferences
            let status = self.policy.update(shouldKeepOnline: keepOnline, preferences: preferences)
            if !self.policy.shouldSendOnline {
                self.onlineTimer?.invalidate()
                self.onlineTimer = nil
            }
            if !preferences.goOfflineAutomatically {
                self.offlineTimer?.invalidate()
                self.offlineTimer = nil
                self.needsOffline = false
            } else if !previous.goOfflineAutomatically {
                self.markMayBeOnline()
            }
            if let status {
                self.updatePresence(status)
            }
        })
    }
    
    deinit {
        assert(self.queue.isCurrent())
        self.shouldKeepOnlinePresenceDisposable?.dispose()
        self.outgoingActivityDisposable?.dispose()
        self.ownPresenceDisposable?.dispose()
        self.currentRequestDisposable.dispose()
        self.onlineTimer?.invalidate()
        self.offlineTimer?.invalidate()
    }

    private func markMayBeOnline() {
        guard self.network.ghostModePreferences.goOfflineAutomatically else { return }
        self.needsOffline = true
        self.scheduleOffline()
    }

    private func scheduleOffline() {
        // Keep the first deadline: a burst of typing/sending must not postpone going offline forever.
        guard self.offlineTimer == nil else { return }
        let timer = SignalKitTimer(timeout: 3.0, repeat: false, completion: { [weak self] in
            guard let self else { return }
            self.offlineTimer = nil
            guard self.network.ghostModePreferences.goOfflineAutomatically else { return }
            let stillReportedOnline = Double(self.ownOnlineUntil) > Date().timeIntervalSince1970
            if self.needsOffline || stillReportedOnline {
                self.needsOffline = false
                self.updatePresence(false)
            }
            if stillReportedOnline {
                self.scheduleOffline()
            }
        }, queue: self.queue)
        self.offlineTimer = timer
        timer.start()
    }

    private func updatePresence(_ isOnline: Bool) {
        let request: Signal<Api.Bool, MTRpcError>
        if isOnline {
            guard self.policy.shouldSendOnline && !self.network.ghostModePreferences.dontSendOnline else { return }
            self.onlineTimer?.invalidate()
            let timer = SignalKitTimer(timeout: 30.0, repeat: false, completion: { [weak self] in
                guard let strongSelf = self else {
                    return
                }
                strongSelf.updatePresence(true)
            }, queue: self.queue)
            self.onlineTimer = timer
            timer.start()
            self.markMayBeOnline()
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolFalse))
        } else {
            // Auto-offline is independent of Don't Send Online. Only a policy change stops heartbeats.
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolTrue))
        }
        self.isPerformingUpdate.set(true)
        self.currentRequestDisposable.set((request
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        |> deliverOn(self.queue)).start(completed: { [weak self] in
            guard let strongSelf = self else {
                return
            }
            strongSelf.isPerformingUpdate.set(false)
        }))
    }
}

final class AccountPresenceManager {
    private let queue = Queue()
    private let impl: QueueLocalObject<AccountPresenceManagerImpl>
    
    init(accountPeerId: PeerId, postbox: Postbox, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network) {
        let queue = self.queue
        self.impl = QueueLocalObject(queue: self.queue, generate: {
            return AccountPresenceManagerImpl(queue: queue, accountPeerId: accountPeerId, postbox: postbox, shouldKeepOnlinePresence: shouldKeepOnlinePresence, network: network)
        })
    }
    
    func isPerformingUpdate() -> Signal<Bool, NoError> {
        return Signal { subscriber in
            let disposable = MetaDisposable()
            self.impl.with { impl in
                disposable.set(impl.isPerformingUpdate.get().start(next: { value in
                    subscriber.putNext(value)
                }))
            }
            return disposable
        }
    }
}
