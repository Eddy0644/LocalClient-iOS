import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

/// The server's complete, ordered rule list, not the lossy settings-screen summary.
enum LocalPresencePrivacyRule: Codable, Equatable {
    case allowAll
    case denyAll
    case contacts(Bool)
    case users(Bool, [Int64])
    case chatParticipants(Bool, [Int64])
    case closeFriends
    case premium
    case bots(Bool)

    init(_ rule: Api.PrivacyRule) {
        switch rule {
        case .privacyValueAllowAll: self = .allowAll
        case .privacyValueDisallowAll: self = .denyAll
        case .privacyValueAllowContacts: self = .contacts(true)
        case .privacyValueDisallowContacts: self = .contacts(false)
        case let .privacyValueAllowUsers(data): self = .users(true, data.users)
        case let .privacyValueDisallowUsers(data): self = .users(false, data.users)
        case let .privacyValueAllowChatParticipants(data): self = .chatParticipants(true, data.chats)
        case let .privacyValueDisallowChatParticipants(data): self = .chatParticipants(false, data.chats)
        case .privacyValueAllowCloseFriends: self = .closeFriends
        case .privacyValueAllowPremium: self = .premium
        case .privacyValueAllowBots: self = .bots(true)
        case .privacyValueDisallowBots: self = .bots(false)
        }
    }

    // Postbox does not support the nested containers synthesized for associated-value enums.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        switch try container.decode(Int32.self, forKey: "t") {
        case 0:
            self = .allowAll
        case 1:
            self = .denyAll
        case 2:
            self = .contacts(try container.decode(Bool.self, forKey: "allow"))
        case 3:
            self = .users(try container.decode(Bool.self, forKey: "allow"), try container.decode([Int64].self, forKey: "ids"))
        case 4:
            self = .chatParticipants(try container.decode(Bool.self, forKey: "allow"), try container.decode([Int64].self, forKey: "ids"))
        case 5:
            self = .closeFriends
        case 6:
            self = .premium
        case 7:
            self = .bots(try container.decode(Bool.self, forKey: "allow"))
        default:
            throw DecodingError.dataCorruptedError(forKey: "t", in: container, debugDescription: "Unknown local presence privacy rule")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        switch self {
        case .allowAll:
            try container.encode(0 as Int32, forKey: "t")
        case .denyAll:
            try container.encode(1 as Int32, forKey: "t")
        case let .contacts(allow):
            try container.encode(2 as Int32, forKey: "t")
            try container.encode(allow, forKey: "allow")
        case let .users(allow, ids):
            try container.encode(3 as Int32, forKey: "t")
            try container.encode(allow, forKey: "allow")
            try container.encode(ids, forKey: "ids")
        case let .chatParticipants(allow, ids):
            try container.encode(4 as Int32, forKey: "t")
            try container.encode(allow, forKey: "allow")
            try container.encode(ids, forKey: "ids")
        case .closeFriends:
            try container.encode(5 as Int32, forKey: "t")
        case .premium:
            try container.encode(6 as Int32, forKey: "t")
        case let .bots(allow):
            try container.encode(7 as Int32, forKey: "t")
            try container.encode(allow, forKey: "allow")
        }
    }
}

struct LocalPresencePrivacyState: Codable, Equatable {
    var rules: [LocalPresencePrivacyRule]?
    var version: Int64 = 0
    /// Only successful edits/pushed rules advance this; a concurrent read cannot defeat a SET.
    var rulesVersion: Int64 = 0
    var snapshotVersion: Int64 = 0
    var membershipVersions: [Int64: Int64] = [:]

    var chatIds: Set<Int64> {
        var result = Set<Int64>()
        for rule in self.rules ?? [] {
            if case let .chatParticipants(_, ids) = rule {
                result.formUnion(ids)
            }
        }
        return result
    }
}

func updateLocalPresencePrivacy(transaction: Transaction, rules: [LocalPresencePrivacyRule]?, chatId: Int64? = nil, isAuthoritative: Bool = true) {
    transaction.updatePreferencesEntry(key: PreferencesKeys.localPresencePrivacy, { entry in
        var state = entry?.get(LocalPresencePrivacyState.self) ?? LocalPresencePrivacyState()
        if rules == nil, let chatId, !state.chatIds.contains(chatId) {
            return entry
        }
        if let rules {
            state.rules = rules
            if isAuthoritative { state.rulesVersion &+= 1 }
            state.snapshotVersion &+= 1
        }
        if let chatId { state.membershipVersions[chatId, default: 0] &+= 1 }
        state.version &+= 1
        return PreferencesEntry(state)
    })
}

struct LocalPresencePrivacyTarget {
    let id: PeerId
    let isContact: Bool
    let isCloseFriend: Bool
    let isPremium: Bool
    let isBot: Bool
}

/// nil means a matching chat-participant rule has not been resolved, not permission to
/// reveal an exact timestamp. Explicit exceptions keep their server-supplied priority.
func localPresencePrivacyAllows(_ rules: [LocalPresencePrivacyRule]?, target: LocalPresencePrivacyTarget, membership: (Int64) -> Bool?) -> Bool? {
    guard let rules else {
        return nil
    }
    for rule in rules {
        switch rule {
        case .allowAll:
            return true
        case .denyAll:
            return false
        case let .contacts(allow):
            if target.isContact { return allow }
        case let .users(allow, ids):
            if ids.contains(target.id.id._internalGetInt64Value()) { return allow }
        case let .chatParticipants(allow, ids):
            var unknown = false
            for id in ids {
                if let member = membership(id) {
                    if member { return allow }
                } else {
                    unknown = true
                }
            }
            if unknown { return nil }
        case .closeFriends:
            if target.isContact && target.isCloseFriend { return true }
        case .premium:
            // This is the target's REAL subscription, not our locally hidden Premium.
            if target.isPremium { return true }
        case let .bots(allow):
            if target.isBot { return allow }
        }
    }
    return false
}

private struct LocalPresencePrivacyInputs: Equatable {
    let state: LocalPresencePrivacyState
    let contacts: Set<PeerId>
    let accountPeerId: PeerId
    let peerIds: Set<PeerId>
    let peers: [PeerId: Peer]
    let groupParticipants: [PeerId: CachedGroupParticipants]

    static func ==(lhs: LocalPresencePrivacyInputs, rhs: LocalPresencePrivacyInputs) -> Bool {
        guard lhs.state == rhs.state, lhs.contacts == rhs.contacts, lhs.peerIds == rhs.peerIds,
              lhs.groupParticipants == rhs.groupParticipants, lhs.peers.count == rhs.peers.count else {
            return false
        }
        for (id, peer) in lhs.peers {
            guard let other = rhs.peers[id], peer.isEqual(other) else { return false }
        }
        return true
    }

    var accountIsPremium: Bool? {
        return (self.peers[self.accountPeerId] as? TelegramUser)?.isPremiumForServer
    }

    func target(_ id: PeerId) -> LocalPresencePrivacyTarget? {
        guard let user = self.peers[id] as? TelegramUser else { return nil }
        return LocalPresencePrivacyTarget(id: id, isContact: self.contacts.contains(id), isCloseFriend: user.flags.contains(.isCloseFriend), isPremium: user.isPremiumForServer, isBot: user.botInfo != nil)
    }
}

/// Account-service lifetime, with one in-flight request per actual membership key. View
/// resubscriptions and observing another peer must neither cancel these requests nor revoke
/// an already resolved peer. Only real privacy/membership generations replace the entries.
private final class LocalPresencePrivacyMembershipCache {
    private struct Generation: Equatable {
        let rules: Int64
        let membership: Int64
    }

    private final class Member {
        let value = ValuePromise<Bool?>(nil, ignoreRepeated: true)
        let disposable = MetaDisposable()
        deinit { self.disposable.dispose() }
    }

    private final class Chat {
        let generation: Generation
        let groupMembers = ValuePromise<Set<PeerId>?>(nil, ignoreRepeated: true)
        let disposable = MetaDisposable()
        var requestedGroupMembers = false
        var members: [PeerId: Member] = [:]

        init(generation: Generation) { self.generation = generation }
        func dispose() {
            self.disposable.dispose()
            for member in self.members.values { member.disposable.dispose() }
            self.members.removeAll()
        }
        deinit { self.dispose() }
    }

    private let queue: Queue
    private var chats: [Int64: Chat] = [:]
    private var snapshotVersion: Int64?

    init(queue: Queue) { self.queue = queue }

    func clear() {
        for chat in self.chats.values { chat.dispose() }
        self.chats.removeAll()
    }

    deinit { self.clear() }

    func prepare(inputs: LocalPresencePrivacyInputs) {
        assert(self.queue.isCurrent())
        if self.snapshotVersion != inputs.state.snapshotVersion {
            self.clear()
            self.snapshotVersion = inputs.state.snapshotVersion
        }
    }

    func membership(network: Network, inputs: LocalPresencePrivacyInputs, chatId: Int64, target: Peer) -> Signal<Bool?, NoError> {
        assert(self.queue.isCurrent())
        let groupId = PeerId(namespace: Namespaces.Peer.CloudGroup, id: PeerId.Id._internalFromInt64Value(chatId))
        let channelId = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(chatId))
        let participants = inputs.groupParticipants[groupId]
        // A complete basic-group list in Postbox is updated by the native participant replay.
        // It is authoritative immediately, including removals, without another full-chat RPC.
        if let participants {
            self.chats.removeValue(forKey: chatId)?.dispose()
            return .single(participants.participants.contains(where: { $0.peerId == target.id }))
        }
        let generation = Generation(rules: inputs.state.snapshotVersion, membership: inputs.state.membershipVersions[chatId] ?? 0)
        let chat: Chat
        if let current = self.chats[chatId], current.generation == generation {
            chat = current
        } else {
            self.chats[chatId]?.dispose()
            chat = Chat(generation: generation)
            self.chats[chatId] = chat
        }
        if inputs.peers[groupId] is TelegramGroup, inputs.peers[channelId] == nil {
            if !chat.requestedGroupMembers {
                chat.requestedGroupMembers = true
                chat.disposable.set((network.request(Api.functions.messages.getFullChat(chatId: chatId))
                |> map { result -> Set<PeerId>? in
                    guard case let .chatFull(data) = result, case let .chatFull(full) = data.fullChat,
                          let participants = CachedGroupParticipants(apiParticipants: full.participants) else { return nil }
                    return Set(participants.participants.map(\.peerId))
                }
                |> `catch` { _ -> Signal<Set<PeerId>?, NoError> in .single(nil) }
                |> deliverOn(self.queue)).start(next: { members in chat.groupMembers.set(members) }))
            }
            return chat.groupMembers.get() |> map { $0?.contains(target.id) }
        }
        guard let peer = inputs.peers[channelId], let channel = apiInputChannel(peer), let inputPeer = apiInputPeer(target) else { return .single(nil) }
        if let member = chat.members[target.id] { return member.value.get() }
        let member = Member()
        chat.members[target.id] = member
        member.disposable.set((network.request(Api.functions.channels.getParticipant(channel: channel, participant: inputPeer))
        |> map { result -> Bool? in
            guard case let .channelParticipant(data) = result else { return nil }
            if case .channelParticipantLeft = data.participant { return false }
            switch ChannelParticipant(apiParticipant: data.participant) {
            case .creator: return true
            case let .member(_, _, _, banInfo, _, _):
                return banInfo.map { $0.isMember && !$0.rights.flags.contains(.banReadMessages) } ?? true
            }
        }
        |> `catch` { error -> Signal<Bool?, NoError> in
            // Failure to inspect membership is unknown, never fabricated permission.
            return .single(error.errorDescription == "USER_NOT_PARTICIPANT" ? false : nil)
        }
        |> deliverOn(self.queue)).start(next: { value in member.value.set(value) }))
        return member.value.get()
    }
}

private func resolveLocalPresencePrivacy(network: Network, inputs: LocalPresencePrivacyInputs, memberships: LocalPresencePrivacyMembershipCache) -> Signal<[PeerId: Bool], NoError> {
    memberships.prepare(inputs: inputs)
    if inputs.accountIsPremium == false {
        return .single(Dictionary(uniqueKeysWithValues: inputs.peerIds.map { ($0, true) }))
    }
    var decisions: [PeerId: Bool] = [:]
    var unresolved: [PeerId: Peer] = [:]
    for id in inputs.peerIds {
        guard let target = inputs.target(id) else { continue }
        if let allowed = localPresencePrivacyAllows(inputs.state.rules, target: target, membership: { _ in nil }) {
            decisions[id] = allowed
        } else if let peer = inputs.peers[id] {
            unresolved[id] = peer
        }
    }
    guard !unresolved.isEmpty, !inputs.state.chatIds.isEmpty else {
        return .single(decisions)
    }
    struct MembershipKey: Hashable {
        let chatId: Int64
        let peerId: PeerId
    }
    var requests: [Signal<(MembershipKey, Bool?), NoError>] = []
    for chatId in inputs.state.chatIds {
        for (peerId, peer) in unresolved {
            let key = MembershipKey(chatId: chatId, peerId: peerId)
            requests.append(memberships.membership(network: network, inputs: inputs, chatId: chatId, target: peer) |> map { (key, $0) })
        }
    }
    let initialDecisions = decisions
    return combineLatest(requests)
    |> map { results -> [PeerId: Bool] in
        var decisions = initialDecisions
        var membership: [MembershipKey: Bool] = [:]
        for (key, value) in results { membership[key] = value }
        for id in unresolved.keys {
            if let target = inputs.target(id) {
                decisions[id] = localPresencePrivacyAllows(inputs.state.rules, target: target, membership: { membership[MembershipKey(chatId: $0, peerId: id)] }) ?? false
            }
        }
        return decisions
    }
}

private func requestLocalPresencePrivacy(accountPeerId: PeerId, postbox: Postbox, network: Network) -> Signal<Never, NoError> {
    return postbox.transaction { transaction in
        return transaction.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rulesVersion ?? 0
    }
    |> mapToSignal { version in
        return network.request(Api.functions.account.getPrivacy(key: .inputPrivacyKeyStatusTimestamp))
        |> retryRequest
        |> mapToSignal { result -> Signal<Never, NoError> in
            return postbox.transaction { transaction in
                // A pushed update or a successful edit arriving while this request was in flight wins.
                let currentVersion = transaction.getPreferencesEntry(key: PreferencesKeys.localPresencePrivacy)?.get(LocalPresencePrivacyState.self)?.rulesVersion ?? 0
                guard currentVersion == version, case let .privacyRules(data) = result else { return }
                let peers = AccumulatedPeers(transaction: transaction, chats: data.chats, users: data.users)
                updatePeers(transaction: transaction, accountPeerId: accountPeerId, peers: peers)
                updateLocalPresencePrivacy(transaction: transaction, rules: data.rules.map(LocalPresencePrivacyRule.init), isAuthoritative: false)
            }
            |> ignoreValues
        }
    }
}

/// Lives with the authorized account, not with a settings/profile screen. Only observed UI
/// presence peers need reciprocity evaluation. The server privacy and Postbox contact/member
/// state remain authoritative; this service never changes a remote privacy rule or subscription.
func managedLocalPresencePrivacy(accountPeerId: PeerId, postbox: Postbox, network: Network, stateManager: AccountStateManager, foreground: Signal<Bool, NoError>, settings: LocalPrivacySettings = .shared) -> Signal<Never, NoError> {
    let queue = Queue(name: "LocalPresencePrivacy")
    let memberships = LocalPresencePrivacyMembershipCache(queue: queue)
    let refresh = combineLatest(foreground |> distinctUntilChanged, settings.signal(accountPeerId: accountPeerId) |> map(\.hideOwnPremium) |> distinctUntilChanged)
    |> mapToSignal { active, enabled -> Signal<Never, NoError> in
        guard active && enabled else { return .complete() }
        return requestLocalPresencePrivacy(accountPeerId: accountPeerId, postbox: postbox, network: network)
        |> then(stateManager.significantStateUpdateCompleted
        |> mapToSignal { _ in requestLocalPresencePrivacy(accountPeerId: accountPeerId, postbox: postbox, network: network) })
    }

    let state = postbox.preferencesView(keys: [PreferencesKeys.localPresencePrivacy])
    |> map { $0.values[PreferencesKeys.localPresencePrivacy]?.get(LocalPresencePrivacyState.self) ?? LocalPresencePrivacyState() }
    |> distinctUntilChanged
    let presentation = settings.signal(accountPeerId: accountPeerId)
    |> deliverOn(queue)
    |> mapToSignal { preferences -> Signal<Never, NoError> in
        let affectedPeerIds = settings.observedPresencePeerIds(accountPeerId: accountPeerId).union(preferences.approximatePeerIds)
        let invalidation = postbox.transaction { transaction in
            transaction.invalidateLocalPeerPresentation(peerIds: affectedPeerIds, accountPeerId: accountPeerId)
        } |> ignoreValues
        guard preferences.hideOwnPremium else {
            memberships.clear()
            return invalidation
        }
        return invalidation |> then(settings.presencePeerIds(accountPeerId: accountPeerId)
        |> deliverOn(queue)
        |> mapToSignal { peerIds -> Signal<Never, NoError> in
            return combineLatest(state, postbox.contactPeerIdsView())
            |> mapToSignal { state, contacts -> Signal<LocalPresencePrivacyInputs, NoError> in
                var keys: [PostboxViewKey] = [.basicPeer(accountPeerId)]
                keys.append(contentsOf: peerIds.map(PostboxViewKey.basicPeer))
                for id in state.chatIds {
                    for namespace in [Namespaces.Peer.CloudGroup, Namespaces.Peer.CloudChannel] {
                        let peerId = PeerId(namespace: namespace, id: PeerId.Id._internalFromInt64Value(id))
                        keys.append(.basicPeer(peerId))
                        if namespace == Namespaces.Peer.CloudGroup { keys.append(.cachedPeerData(peerId: peerId)) }
                    }
                }
                return postbox.combinedView(keys: keys)
                |> map { view in
                    var peers: [PeerId: Peer] = [:]
                    var participants: [PeerId: CachedGroupParticipants] = [:]
                    for (key, value) in view.views {
                        if case let .basicPeer(id) = key, let peer = (value as? BasicPeerView)?.peer { peers[id] = peer }
                        if case let .cachedPeerData(id) = key, let group = (value as? CachedPeerDataView)?.cachedPeerData as? CachedGroupData,
                           let members = group.participants { participants[id] = members }
                    }
                    return LocalPresencePrivacyInputs(state: state, contacts: contacts.peerIds, accountPeerId: accountPeerId, peerIds: peerIds, peers: peers, groupParticipants: participants)
                }
            }
            |> distinctUntilChanged
            |> deliverOn(queue)
            |> mapToSignal { inputs in
                return resolveLocalPresencePrivacy(network: network, inputs: inputs, memberships: memberships)
                |> mapToSignal { decisions -> Signal<Never, NoError> in
                    let changed = settings.updatePresencePrivacy(accountPeerId: accountPeerId, accountIsPremium: inputs.accountIsPremium, sharesPresence: decisions)
                    guard !changed.isEmpty else { return .complete() }
                    return postbox.transaction { transaction in
                        transaction.invalidateLocalPeerPresentation(peerIds: changed)
                    } |> ignoreValues
                }
            }
        })
    }
    return Signal { subscriber in
        // A new authorized Account must not inherit derived allow decisions from an earlier
        // Account instance for the same user (logout/relogin, or an in-process recreation).
        let _ = settings.updatePresencePrivacy(accountPeerId: accountPeerId, accountIsPremium: nil, sharesPresence: [:])
        let disposable = (combineLatest(refresh, presentation) |> ignoreValues).start(next: subscriber.putNext, completed: subscriber.putCompletion)
        return ActionDisposable {
            disposable.dispose()
            queue.async { memberships.clear() }
        }
    }
}
