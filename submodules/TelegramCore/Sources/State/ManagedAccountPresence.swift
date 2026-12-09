import Foundation
internal import TelegramApi
import Postbox
import SwiftSignalKit
import MtProtoKit

private typealias SignalKitTimer = SwiftSignalKit.Timer


private final class AccountPresenceManagerImpl {
    private let queue: Queue
    private let network: Network
    private let onlineRefreshInterval: Double
    private let automaticOfflineDelay: Double
    let isPerformingUpdate = ValuePromise<Bool>(false, ignoreRepeated: true)
    
    private var shouldKeepOnlinePresenceDisposable: Disposable?
    private let currentRequestDisposable = MetaDisposable()
    private var onlineTimer: SignalKitTimer?
    private var automaticOfflineTimer: SignalKitTimer?
    private var activityDisposable: Disposable?
    private var forceOffline = false
    
    private var wasOnline: Bool = false
    
    init(queue: Queue, accountPeerId: PeerId, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network, settings: LocalPrivacySettings, onlineRefreshInterval: Double, automaticOfflineDelay: Double) {
        self.queue = queue
        self.network = network
        self.onlineRefreshInterval = onlineRefreshInterval
        self.automaticOfflineDelay = automaticOfflineDelay

        self.activityDisposable = (network.accountPresenceActivity.signal()
        |> deliverOn(self.queue)).start(next: { [weak self] in
            self?.requestAutomaticOffline()
        })
        
        // Gate only this consumer: state sync, qts acknowledgements and wakeups still need the
        // account's actual foreground signal. combineLatest also prevents an initial online RPC
        // before this account's persisted preference has been read.
        self.shouldKeepOnlinePresenceDisposable = (combineLatest(
            shouldKeepOnlinePresence,
            settings.signal(accountPeerId: accountPeerId)
        )
        |> deliverOn(self.queue)).start(next: { [weak self] foreground, preferences in
            guard let `self` = self else {
                return
            }
            let value = foreground && !preferences.ghostMode
            let forceOfflineChanged = self.forceOffline != preferences.forceOffline
            self.forceOffline = preferences.forceOffline
            let presenceChanged = self.wasOnline != value
            if presenceChanged {
                self.wasOnline = value
                self.updatePresence(value)
            }
            if forceOfflineChanged {
                self.automaticOfflineTimer?.invalidate()
                self.automaticOfflineTimer = nil
                if self.forceOffline && !(presenceChanged && !value) {
                    // Also send on a cold launch: the cached local self-presence is synthetic,
                    // and another client or a previous process may have left the account online.
                    self.sendStatus(false)
                }
            }
        })
    }
    
    deinit {
        assert(self.queue.isCurrent())
        self.shouldKeepOnlinePresenceDisposable?.dispose()
        self.currentRequestDisposable.dispose()
        self.onlineTimer?.invalidate()
        self.automaticOfflineTimer?.invalidate()
        self.activityDisposable?.dispose()
    }

    private func requestAutomaticOffline() {
        guard self.forceOffline, self.automaticOfflineTimer == nil else { return }
        // Like AyuGram's worker, bound online blinks to one coalesced three-second interval.
        // Continuous activity must not postpone this deadline; idle accounts send no heartbeat.
        let timer = SignalKitTimer(timeout: self.automaticOfflineDelay, repeat: false, completion: { [weak self] in
            guard let self = self else { return }
            self.automaticOfflineTimer = nil
            if self.forceOffline { self.sendStatus(false) }
        }, queue: self.queue)
        self.automaticOfflineTimer = timer
        timer.start()
    }
    
    private func updatePresence(_ isOnline: Bool) {
        if isOnline {
            let timer = SignalKitTimer(timeout: self.onlineRefreshInterval, repeat: false, completion: { [weak self] in
                guard let strongSelf = self, strongSelf.wasOnline else {
                    return
                }
                strongSelf.updatePresence(true)
            }, queue: self.queue)
            self.onlineTimer = timer
            timer.start()
        } else {
            self.onlineTimer?.invalidate()
            self.onlineTimer = nil
            self.automaticOfflineTimer?.invalidate()
            self.automaticOfflineTimer = nil
        }
        self.sendStatus(isOnline)
    }

    private func sendStatus(_ isOnline: Bool) {
        let request = self.network.request(Api.functions.account.updateStatus(offline: isOnline ? .boolFalse : .boolTrue))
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
        if isOnline { self.requestAutomaticOffline() }
    }
}

final class AccountPresenceManager {
    private let queue: Queue
    private let impl: QueueLocalObject<AccountPresenceManagerImpl>
    
    // Internal queue/interval injection lets the real manager's cancellation and heartbeat be
    // tested without waiting for the production 30-second refresh.
    init(accountPeerId: PeerId, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network, settings: LocalPrivacySettings = .shared, queue: Queue = Queue(), onlineRefreshInterval: Double = 30.0, automaticOfflineDelay: Double = 3.0) {
        self.queue = queue
        self.impl = QueueLocalObject(queue: self.queue, generate: {
            return AccountPresenceManagerImpl(queue: queue, accountPeerId: accountPeerId, shouldKeepOnlinePresence: shouldKeepOnlinePresence, network: network, settings: settings, onlineRefreshInterval: onlineRefreshInterval, automaticOfflineDelay: automaticOfflineDelay)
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
