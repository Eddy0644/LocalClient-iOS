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
    let isPerformingUpdate = ValuePromise<Bool>(false, ignoreRepeated: true)
    
    private var shouldKeepOnlinePresenceDisposable: Disposable?
    private let currentRequestDisposable = MetaDisposable()
    private var onlineTimer: SignalKitTimer?
    
    private var wasOnline: Bool = false
    
    init(queue: Queue, accountPeerId: PeerId, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network, settings: LocalPrivacySettings, onlineRefreshInterval: Double) {
        self.queue = queue
        self.network = network
        self.onlineRefreshInterval = onlineRefreshInterval
        
        // Gate only this consumer: state sync, qts acknowledgements and wakeups still need the
        // account's actual foreground signal. combineLatest also prevents an initial online RPC
        // before this account's persisted preference has been read.
        self.shouldKeepOnlinePresenceDisposable = (combineLatest(
            shouldKeepOnlinePresence,
            settings.signal(accountPeerId: accountPeerId) |> map { $0.ghostMode } |> distinctUntilChanged
        )
        |> map { shouldKeepOnlinePresence, ghostMode in
            return shouldKeepOnlinePresence && !ghostMode
        }
        |> distinctUntilChanged
        |> deliverOn(self.queue)).start(next: { [weak self] value in
            guard let `self` = self else {
                return
            }
            if self.wasOnline != value {
                self.wasOnline = value
                self.updatePresence(value)
            }
        })
    }
    
    deinit {
        assert(self.queue.isCurrent())
        self.shouldKeepOnlinePresenceDisposable?.dispose()
        self.currentRequestDisposable.dispose()
        self.onlineTimer?.invalidate()
    }
    
    private func updatePresence(_ isOnline: Bool) {
        let request: Signal<Api.Bool, MTRpcError>
        if isOnline {
            let timer = SignalKitTimer(timeout: self.onlineRefreshInterval, repeat: false, completion: { [weak self] in
                guard let strongSelf = self, strongSelf.wasOnline else {
                    return
                }
                strongSelf.updatePresence(true)
            }, queue: self.queue)
            self.onlineTimer = timer
            timer.start()
            request = self.network.request(Api.functions.account.updateStatus(offline: .boolFalse))
        } else {
            self.onlineTimer?.invalidate()
            self.onlineTimer = nil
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
    private let queue: Queue
    private let impl: QueueLocalObject<AccountPresenceManagerImpl>
    
    // Internal queue/interval injection lets the real manager's cancellation and heartbeat be
    // tested without waiting for the production 30-second refresh.
    init(accountPeerId: PeerId, shouldKeepOnlinePresence: Signal<Bool, NoError>, network: Network, settings: LocalPrivacySettings = .shared, queue: Queue = Queue(), onlineRefreshInterval: Double = 30.0) {
        self.queue = queue
        self.impl = QueueLocalObject(queue: self.queue, generate: {
            return AccountPresenceManagerImpl(queue: queue, accountPeerId: accountPeerId, shouldKeepOnlinePresence: shouldKeepOnlinePresence, network: network, settings: settings, onlineRefreshInterval: onlineRefreshInterval)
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
