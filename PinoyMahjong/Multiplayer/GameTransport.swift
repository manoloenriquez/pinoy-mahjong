import Foundation
import MahjongNet

/// The app's view of a multiplayer wire: send messages, hear messages, hear
/// peers come and go. MainActor-confined — transports hop their delegate
/// callbacks onto the main actor before surfacing them, so the view models
/// never think about threads.
///
/// Peers are keyed by stable String IDs (not MCPeerID — it isn't Sendable and
/// would leak MultipeerConnectivity into every consumer).
@MainActor
protocol GameTransport: AnyObject {
    /// This device's own peer ID.
    var localPeerID: String { get }
    /// Every decoded message, with the sender's peer ID.
    var onMessage: ((_ peerID: String, _ message: NetMessage) -> Void)? { get set }
    /// Connection transitions for remote peers (true = connected).
    var onPeerChange: ((_ peerID: String, _ connected: Bool) -> Void)? { get set }
    /// Send to one peer, or broadcast to all connected peers when nil.
    func send(_ message: NetMessage, to peerID: String?)
    /// Tear down the session. The object is dead afterwards.
    func disconnect()
}

extension GameTransport {
    func broadcast(_ message: NetMessage) {
        send(message, to: nil)
    }
}

/// An in-process transport pair for tests and development: two endpoints
/// whose sends surface as the other end's receives on the next main-actor
/// hop. Lets a host and a peer view model run a full game in one process
/// with no radios involved.
@MainActor
final class LoopbackTransport: GameTransport {
    let localPeerID: String
    var onMessage: ((String, NetMessage) -> Void)?
    var onPeerChange: ((String, Bool) -> Void)?

    private weak var other: LoopbackTransport?

    private init(localPeerID: String) {
        self.localPeerID = localPeerID
    }

    /// Builds a connected pair. Both ends immediately report each other as
    /// connected on the next main-actor turn.
    static func pair(hostID: String = "loopback-host", peerID: String = "loopback-peer") -> (host: LoopbackTransport, peer: LoopbackTransport) {
        let host = LoopbackTransport(localPeerID: hostID)
        let peer = LoopbackTransport(localPeerID: peerID)
        host.other = peer
        peer.other = host
        Task { @MainActor in
            host.onPeerChange?(peerID, true)
            peer.onPeerChange?(hostID, true)
        }
        return (host, peer)
    }

    func send(_ message: NetMessage, to peerID: String?) {
        guard let other, peerID == nil || peerID == other.localPeerID else { return }
        let sender = localPeerID
        // Async hop mirrors a real transport: the receiver never re-enters
        // its own send call stack.
        Task { @MainActor in
            other.onMessage?(sender, message)
        }
    }

    func disconnect() {
        let sender = localPeerID
        if let other {
            Task { @MainActor in
                other.onPeerChange?(sender, false)
            }
        }
        other = nil
    }
}
