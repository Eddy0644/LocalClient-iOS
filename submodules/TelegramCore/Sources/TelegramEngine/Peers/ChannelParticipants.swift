import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit


public struct RenderedChannelParticipant: Equatable {
    public let participant: ChannelParticipant
    public let peer: EnginePeer
    public let peers: [EnginePeer.Id: EnginePeer]
    public let presences: [PeerId: PeerPresence]

    public init(participant: ChannelParticipant, peer: EnginePeer, peers: [EnginePeer.Id: EnginePeer] = [:], presences: [PeerId: PeerPresence] = [:]) {
        self.participant = participant
        self.peer = peer
        self.peers = peers
        self.presences = presences
    }

    public static func ==(lhs: RenderedChannelParticipant, rhs: RenderedChannelParticipant) -> Bool {
        guard lhs.participant == rhs.participant, lhs.peer == rhs.peer else {
            return false
        }
        // Associated users may share the entire RPC's dictionaries. Only this member's
        // presence belongs to its row; an unrelated user's activity must not redraw it.
        switch (lhs.presences[lhs.peer.id], rhs.presences[rhs.peer.id]) {
        case let (lhs?, rhs?):
            return lhs.isEqual(to: rhs)
        case (nil, nil):
            return true
        default:
            return false
        }
    }
}
