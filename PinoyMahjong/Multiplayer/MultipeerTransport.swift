import Foundation
import MultipeerConnectivity
import UIKit
import MahjongNet

/// MultipeerConnectivity is thread-safe but predates Sendable; this box
/// documents each cross-thread hop of an MC reference type.
private struct UnsafeBox<T>: @unchecked Sendable {
    let value: T
}

/// MultipeerConnectivity-backed transport. The host advertises the service
/// and auto-accepts invitations; joiners browse and invite a discovered host.
/// All delegate callbacks (arbitrary MC queues) hop to the main actor before
/// touching state or surfacing to callbacks.
@MainActor
final class MultipeerTransport: NSObject, GameTransport {
    /// Bonjour service type: ≤15 chars, lowercase letters/digits/hyphens.
    /// Must match NSBonjourServices in Info.plist.
    static let serviceType = "pnymahjong"

    enum Mode {
        case host
        case joiner
    }

    let mode: Mode
    /// The user-facing device name, sent in `hello` and shown in rosters.
    let displayName: String

    var onMessage: ((String, NetMessage) -> Void)?
    var onPeerChange: ((String, Bool) -> Void)?
    /// Joiner-only: nearby hosts appearing/disappearing while browsing.
    var onFoundHost: ((String) -> Void)?
    var onLostHost: ((String) -> Void)?
    /// Advertising or browsing could not start — almost always the Local
    /// Network permission being off. Lobby-only concern, so it lives on the
    /// concrete transport rather than the `GameTransport` protocol.
    var onDiscoveryFailed: (() -> Void)?

    var localPeerID: String {
        myPeerID.displayName
    }

    private let myPeerID: MCPeerID
    // `nonisolated(unsafe)`: MC types predate Sendable but are internally
    // thread-safe; every live mutation happens on the main actor (the class
    // is @MainActor) and the only nonisolated reader is deinit's teardown.
    nonisolated(unsafe) private let session: MCSession
    nonisolated(unsafe) private var advertiser: MCNearbyServiceAdvertiser?
    nonisolated(unsafe) private var browser: MCNearbyServiceBrowser?
    /// Peer-key → live MCPeerID, for targeted sends and invitations.
    private var knownPeers: [String: MCPeerID] = [:]

    /// `displayName` is the player's chosen name; blank falls back to the
    /// device name so there's always something to show.
    init(mode: Mode, displayName: String) {
        self.mode = mode
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = trimmed.isEmpty ? UIDevice.current.name : trimmed
        let name = String(chosen.prefix(40))
        self.displayName = name
        // MCPeerID display names must be unique in a session; two identically
        // named iPhones would otherwise collide. The suffix never shows in UI
        // (rosters use the clean name from `hello`).
        self.myPeerID = MCPeerID(displayName: Self.peerName(for: name))
        self.session = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    /// MCPeerID raises an exception (a crash) when the name exceeds 63 UTF-8
    /// BYTES, which a short run of emoji does. The suffix is long enough that
    /// two devices with the same name never share an ID, because the ID is
    /// what assigns seats.
    static func peerName(for name: String) -> String {
        let suffix = "#" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        var short = name
        while short.utf8.count + suffix.utf8.count > 63 { short.removeLast() }
        return (short.isEmpty ? "Player" : short) + suffix
    }

    func start() {
        switch mode {
        case .host:
            let advertiser = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: nil, serviceType: Self.serviceType)
            advertiser.delegate = self
            advertiser.startAdvertisingPeer()
            self.advertiser = advertiser
        case .joiner:
            let browser = MCNearbyServiceBrowser(peer: myPeerID, serviceType: Self.serviceType)
            browser.delegate = self
            browser.startBrowsingForPeers()
            self.browser = browser
        }
    }

    /// Joiners lock in once connected to a host; new-game traffic stops.
    func stopDiscovery() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
    }

    /// Joiner-only: invite a discovered host into our session.
    func invite(_ hostID: String) {
        guard let peer = knownPeers[hostID], let browser else { return }
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 20)
    }

    func send(_ message: NetMessage, to peerID: String?) {
        let targets: [MCPeerID]
        if let peerID {
            guard let peer = knownPeers[peerID], session.connectedPeers.contains(peer) else { return }
            targets = [peer]
        } else {
            targets = session.connectedPeers
        }
        guard !targets.isEmpty, let data = try? MessageCodec.encode(message) else { return }
        // .reliable is ordered per peer — the CommitLog's in-order guarantee
        // rests on this.
        try? session.send(data, toPeers: targets, with: .reliable)
    }

    /// Joiner-only: leave the current session (rejected, or the game started
    /// without us) but keep browsing so another table can still be joined.
    /// Without leaving, a rejected device stays in the host's
    /// `connectedPeers` and receives every subsequent broadcast — including
    /// `start`, the ghost-east entry path.
    func leaveSession() {
        session.disconnect()
        if mode == .joiner {
            browser?.startBrowsingForPeers()
        }
    }

    func disconnect() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        advertiser = nil
        browser = nil
        session.disconnect()
        knownPeers.removeAll()
    }

    deinit {
        // Belt-and-braces: callers own teardown via disconnect(), but a
        // deallocated transport must not leave the radio advertising or the
        // session half-open.
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session.disconnect()
    }

    // MARK: - Main-actor handlers (hopped from MC's queues)

    private func handlePeerState(_ peer: MCPeerID, state: MCSessionState) {
        let key = peer.displayName
        switch state {
        case .connected:
            knownPeers[key] = peer
            onPeerChange?(key, true)
        case .notConnected:
            knownPeers[key] = nil
            onPeerChange?(key, false)
        case .connecting:
            break
        @unknown default:
            break
        }
    }

    private func handleData(_ data: Data, from peer: MCPeerID) {
        guard let message = try? MessageCodec.decode(data) else { return }
        onMessage?(peer.displayName, message)
    }
}

// MARK: - MCSessionDelegate

extension MultipeerTransport: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let boxed = UnsafeBox(value: peerID)
        Task { @MainActor in
            self.handlePeerState(boxed.value, state: state)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let boxed = UnsafeBox(value: peerID)
        Task { @MainActor in
            self.handleData(data, from: boxed.value)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

// MARK: - MCNearbyServiceAdvertiserDelegate (host)

extension MultipeerTransport: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        // Auto-accept: the lobby roster (capped at 3 joiners) is enforced at
        // the hello/roster layer, not here.
        let boxedHandler = UnsafeBox(value: invitationHandler)
        Task { @MainActor in
            boxedHandler.value(true, self.session)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in
            self.onDiscoveryFailed?()
        }
    }
}

// MARK: - MCNearbyServiceBrowserDelegate (joiner)

extension MultipeerTransport: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let boxed = UnsafeBox(value: peerID)
        Task { @MainActor in
            self.knownPeers[boxed.value.displayName] = boxed.value
            self.onFoundHost?(boxed.value.displayName)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        let boxed = UnsafeBox(value: peerID)
        Task { @MainActor in
            // Keep the MCPeerID if we're mid-session with it; only browsing
            // metadata goes away.
            if !self.session.connectedPeers.contains(boxed.value) {
                self.knownPeers[boxed.value.displayName] = nil
            }
            self.onLostHost?(boxed.value.displayName)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in
            self.onDiscoveryFailed?()
        }
    }
}
