import Foundation
internal import TelegramApi
import Postbox
import SwiftSignalKit

private func hashForCountAndIds(count: Int32, ids: [Int64]) -> Int64 {
    var acc: UInt64 = 0
    
    combineInt64Hash(&acc, with: UInt64(count))
    
    for id in ids {
        combineInt64Hash(&acc, with: UInt64(bitPattern: id))
    }
    return finalizeInt64Hash(acc)
}

@discardableResult
private func applyContactRelationships(transaction: Transaction, ids: Set<PeerId>, mutual: [PeerId: Bool]) -> Set<PeerId> {
    var changed: [Peer] = []
    var missing = Set<PeerId>()
    for id in ids {
        guard let isMutual = mutual[id] else { continue }
        guard let user = transaction.getPeer(id) as? TelegramUser else {
            missing.insert(id)
            continue
        }
        guard user.flags.contains(.mutualContact) != isMutual else { continue }
        // Change just this bit on the current record, not a possibly older copy of the profile.
        changed.append(user.withUpdatedFlags(isMutual ? user.flags.union(.mutualContact) : user.flags.subtracting(.mutualContact)))
    }
    if !changed.isEmpty {
        transaction.updatePeersInternal(changed, update: { _, updated in updated })
    }
    return missing
}

func syncContactsOnce(network: Network, postbox: Postbox, accountPeerId: PeerId, refreshRelationships: Bool = false) -> Signal<Never, NoError> {
    return postbox.transaction { transaction -> (Set<PeerId>, Int64) in
        let ids = transaction.getContactPeerIds()
        // Telegram's contacts hash covers saved_count and IDs, not Contact.mutual.
        if refreshRelationships {
            return (ids, 0)
        }
        let userIds = ids.compactMap { $0.namespace == Namespaces.Peer.CloudUser ? $0.id._internalGetInt64Value() : nil }
        return (ids, hashForCountAndIds(count: transaction.getRemoteContactCount(), ids: userIds.sorted()))
    }
    |> mapToSignal { initialIds, hash -> Signal<Never, NoError> in
        return network.request(Api.functions.contacts.getContacts(hash: hash), automaticFloodWait: false)
        |> `catch` { _ -> Signal<Api.contacts.Contacts, NoError> in .complete() }
        |> mapToSignal { response -> Signal<Never, NoError> in
            guard case let .contacts(data) = response else { return .complete() }
            var mutual: [PeerId: Bool] = [:]
            for case let .contact(contact) in data.contacts {
                let id = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(contact.userId))
                if case .boolTrue = contact.mutual {
                    mutual[id] = true
                } else {
                    mutual[id] = false
                }
            }
            return postbox.transaction { transaction -> Signal<Void, NoError> in
                let currentIds = transaction.getContactPeerIds()
                transaction.replaceRemoteContactCount(data.savedCount)
                if initialIds.isEmpty && currentIds.isEmpty {
                    let users = data.users.filter { mutual[$0.peerId] != nil }
                    var insertSignal: Signal<Void, NoError> = .complete()
                    for s in stride(from: 0, to: users.count, by: 500) {
                        let partUsers = Array(users[s ..< min(s + 500, users.count)])
                        let partSignal = postbox.transaction { transaction -> Void in
                            let part = AccumulatedPeers(users: partUsers)
                            updatePeers(transaction: transaction, accountPeerId: accountPeerId, peers: part)
                            let ids = Set(part.users.keys)
                            applyContactRelationships(transaction: transaction, ids: ids, mutual: mutual)
                            transaction.replaceContactPeerIds(transaction.getContactPeerIds().union(ids))
                        }
                        |> delay(0.1, queue: Queue.concurrentDefaultQueue())
                        insertSignal = insertSignal |> then(partSignal)
                    }
                    return insertSignal
                }

                var ids = Set(mutual.keys)
                // A local add or delete while getContacts was in flight wins over its snapshot.
                if initialIds != currentIds {
                    ids.subtract(initialIds.subtracting(currentIds))
                    ids.formUnion(currentIds.subtracting(initialIds))
                }
                // Older versions could store a contact ID without its corresponding peer.
                var missing = applyContactRelationships(transaction: transaction, ids: currentIds, mutual: mutual)
                missing.formUnion(ids.subtracting(currentIds))
                if !missing.isEmpty {
                    let peers = AccumulatedPeers(users: data.users.filter { missing.contains($0.peerId) })
                    updatePeers(transaction: transaction, accountPeerId: accountPeerId, peers: peers)
                    applyContactRelationships(transaction: transaction, ids: missing, mutual: mutual)
                }
                if ids != currentIds {
                    transaction.replaceContactPeerIds(ids)
                }
                return .complete()
            }
            |> switchToLatest
            |> ignoreValues
        }
    }
}

func _internal_deleteContactPeerInteractively(account: Account, peerId: PeerId) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Signal<Never, NoError> in
        if let peer = transaction.getPeer(peerId), let inputUser = apiInputUser(peer) {
            return account.network.request(Api.functions.contacts.deleteContacts(id: [inputUser]))
            |> map(Optional.init)
            |> `catch` { _ -> Signal<Api.Updates?, NoError> in
                return .single(nil)
            }
            |> mapToSignal { updates -> Signal<Void, NoError> in
                if let updates = updates {
                    account.stateManager.addUpdates(updates)
                }
                return account.postbox.transaction { transaction -> Void in
                    if let user = peer as? TelegramUser {
                        _internal_updatePeerIsContact(transaction: transaction, user: user, isContact: false)
                    }
                    
                    var peerIds = transaction.getContactPeerIds()
                    if peerIds.contains(peerId) {
                        peerIds.remove(peerId)
                        transaction.replaceContactPeerIds(peerIds)
                    }
                }
            }
            |> ignoreValues
        } else {
            return .complete()
        }
    }
    |> switchToLatest
}

func _internal_deleteContacts(account: Account, peerIds: [PeerId]) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Signal<Never, NoError> in
        let users = peerIds.compactMap { transaction.getPeer($0) }
        let inputUsers: [Api.InputUser] = users.compactMap { apiInputUser($0) }
        if !inputUsers.isEmpty {
            return account.network.request(Api.functions.contacts.deleteContacts(id: inputUsers))
            |> map(Optional.init)
            |> `catch` { _ -> Signal<Api.Updates?, NoError> in
                return .single(nil)
            }
            |> mapToSignal { updates -> Signal<Void, NoError> in
                if let updates = updates {
                    account.stateManager.addUpdates(updates)
                }
                return account.postbox.transaction { transaction -> Void in
                    for user in users {
                        if let user = user as? TelegramUser {
                            _internal_updatePeerIsContact(transaction: transaction, user: user, isContact: false)
                        }
                    }
                    
                    let updatedContactPeerIds = transaction.getContactPeerIds().filter { !peerIds.contains($0) }
                    transaction.replaceContactPeerIds(updatedContactPeerIds)
                }
            }
            |> ignoreValues
        } else {
            return .complete()
        }
    }
    |> switchToLatest
}

func _internal_deleteAllContacts(account: Account) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> [Api.InputUser] in
        return transaction.getContactPeerIds().compactMap(transaction.getPeer).compactMap({ apiInputUser($0) }).compactMap({ $0 })
    }
    |> mapToSignal { users -> Signal<Never, NoError> in
        let deleteContacts = account.network.request(Api.functions.contacts.deleteContacts(id: users))
        |> map(Optional.init)
        |> `catch` { _ -> Signal<Api.Updates?, NoError> in
            return .single(nil)
        }
        let deleteImported = account.network.request(Api.functions.contacts.resetSaved())
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        return combineLatest(deleteContacts, deleteImported)
        |> mapToSignal { updates, _ -> Signal<Never, NoError> in
            return account.postbox.transaction { transaction -> Void in
                transaction.replaceContactPeerIds(Set())
                transaction.clearDeviceContactImportInfoIdentifiers()
            }
            |> mapToSignal { _ -> Signal<Void, NoError> in
                account.restartContactManagement()
                if let updates = updates {
                    account.stateManager.addUpdates(updates)
                }
                
                return .complete()
            }
            |> ignoreValues
        }
    }
}

func _internal_resetSavedContacts(network: Network) -> Signal<Void, NoError> {
    return network.request(Api.functions.contacts.resetSaved())
    |> `catch` { _ -> Signal<Api.Bool, NoError> in
        return .single(.boolFalse)
    }
    |> mapToSignal { _ -> Signal<Void, NoError> in
        return .complete()
    }
}
