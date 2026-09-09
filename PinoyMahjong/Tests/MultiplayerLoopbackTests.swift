import Testing
import Foundation
import MahjongCore
import MahjongNet
@testable import PinoyMahjong

/// A renderer that draws nothing and animates instantly — the loopback games
/// below exercise the full view-model + protocol stack with no SpriteKit.
@MainActor
private final class NullRenderer: BoardRenderer {
    func presentDeal(_ state: GameState) async {}
    func animate(from old: GameState, to new: GameState, events: [GameEvent]) async {}
    func sync(_ state: GameState, selected: HandTileSlot?) {}
    func updateDisplay(_ display: BoardDisplay) {}
}

/// A transport wrapper that can silently swallow, rewrite, or just observe
/// outgoing messages — the loopback pair is otherwise lossless, which would
/// leave the gap/mismatch/resync/watchdog recovery paths untested.
@MainActor
private final class LossyTransport: GameTransport {
    private let inner: LoopbackTransport
    /// Return true to drop the outgoing message on the floor.
    var shouldDrop: (NetMessage) -> Bool = { _ in false }
    /// Rewrite an outgoing message (fault injection for corrupted payloads).
    var transform: (NetMessage) -> NetMessage = { $0 }
    /// Sees every message that actually goes out, after drop and transform.
    var onSend: (NetMessage) -> Void = { _ in }
    private(set) var droppedCount = 0

    init(wrapping inner: LoopbackTransport) {
        self.inner = inner
    }

    var localPeerID: String { inner.localPeerID }
    var onMessage: ((String, NetMessage) -> Void)? {
        get { inner.onMessage }
        set { inner.onMessage = newValue }
    }
    var onPeerChange: ((String, Bool) -> Void)? {
        get { inner.onPeerChange }
        set { inner.onPeerChange = newValue }
    }

    func send(_ message: NetMessage, to peerID: String?) {
        if shouldDrop(message) {
            droppedCount += 1
            return
        }
        let outgoing = transform(message)
        onSend(outgoing)
        inner.send(outgoing, to: peerID)
    }

    func disconnect() {
        inner.disconnect()
    }
}

/// End-to-end multiplayer over an in-process transport pair: a host view
/// model and a peer view model play a real hand (2 humans + 2 bots), with
/// both "humans" auto-played the way the UI would drive them.
@MainActor
@Suite("Loopback multiplayer")
struct MultiplayerLoopbackTests {
    private func makeConfig(hostID: String, peerID: String, seed: UInt64) -> GameConfig {
        GameConfig(
            seed: seed,
            difficultyRaw: Difficulty.normal.rawValue,
            seats: [
                .east: .peer(id: hostID, name: "Host"),
                .south: .peer(id: peerID, name: "Guest"),
                .west: .bot(name: "Nena"),
                .north: .bot(name: "Turing"),
            ]
        )
    }

    private func makeGame(seed: UInt64) -> (host: GameViewModel, peer: GameViewModel, renderers: [NullRenderer]) {
        let (hostT, peerT) = LoopbackTransport.pair()
        let config = makeConfig(hostID: hostT.localPeerID, peerID: peerT.localPeerID, seed: seed)
        let host = GameViewModel()
        let peer = GameViewModel()
        let renderers = [NullRenderer(), NullRenderer()]
        host.attachRenderer(renderers[0])
        peer.attachRenderer(renderers[1])
        host.selectSpeed(.fast)
        host.startMultiplayerGame(config: config, transport: hostT, isHost: true)
        peer.startMultiplayerGame(config: config, transport: peerT, isHost: false)
        return (host, peer, renderers)
    }

    /// Drive the local human like the UI would: pass every claim prompt,
    /// discard the first legal tile on our turn.
    private func autoplay(_ vm: GameViewModel) {
        if vm.claimPrompt != nil {
            vm.respondToClaim(.pass)
            return
        }
        guard vm.isHumanTurn, let state = vm.state else { return }
        let discard = Reducer.legalActions(in: state, for: vm.localSeat, rules: vm.rules)
            .compactMap { action -> Tile? in
                if case .discard(let tile) = action { return tile }
                return nil
            }
            .first
        if let discard {
            vm.tileTapped(discard)
            vm.tileTapped(discard) // second tap confirms the discard
        }
    }

    /// Like `makeGame`, but both wires are wrapped so a test can observe or
    /// tamper with traffic in either direction.
    private func makeObservedGame(seed: UInt64) -> (
        host: GameViewModel, peer: GameViewModel, renderers: [NullRenderer],
        hostWire: LossyTransport, peerWire: LossyTransport
    ) {
        let (hostT, peerT) = LoopbackTransport.pair()
        let hostWire = LossyTransport(wrapping: hostT)
        let peerWire = LossyTransport(wrapping: peerT)
        let config = makeConfig(hostID: hostT.localPeerID, peerID: peerT.localPeerID, seed: seed)
        let host = GameViewModel()
        let peer = GameViewModel()
        let renderers = [NullRenderer(), NullRenderer()]
        host.attachRenderer(renderers[0])
        peer.attachRenderer(renderers[1])
        host.selectSpeed(.fast)
        host.startMultiplayerGame(config: config, transport: hostWire, isHost: true)
        peer.startMultiplayerGame(config: config, transport: peerWire, isHost: false)
        return (host, peer, renderers, hostWire, peerWire)
    }

    @Test("A full hand converges on both devices with no resync", .timeLimit(.minutes(5)))
    func fullHandConverges() async throws {
        let (host, peer, renderers, _, peerWire) = makeObservedGame(seed: 20_260_722)
        defer { _ = renderers }
        // "Identical state after every commit" (AC-7) means the peer never
        // had to fall back on a snapshot — count the repair path explicitly,
        // otherwise a diverge-then-resync run would pass on final equality.
        var resyncRequests = 0
        peerWire.onSend = { message in
            if case .resyncRequest = message { resyncRequests += 1 }
        }

        var ticks = 0
        while (host.outcome == nil || peer.outcome == nil), ticks < 4000 {
            autoplay(host)
            autoplay(peer)
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }

        #expect(host.outcome != nil, "host hand never finished")
        #expect(peer.outcome != nil, "peer hand never finished")
        let hostState = try #require(host.state)
        let peerState = try #require(peer.state)
        #expect(MessageCodec.checksum(of: hostState) == MessageCodec.checksum(of: peerState))
        #expect(host.markers == peer.markers)
        #expect(host.outcome == peer.outcome)
        #expect(resyncRequests == 0, "peer diverged and recovered via \(resyncRequests) resync(s)")

        // The host deals the next hand; the peer follows the wire message.
        host.startNextHand(seed: 7)
        var handTicks = 0
        while (peer.outcome != nil || host.outcome != nil), handTicks < 400 {
            try await Task.sleep(for: .milliseconds(25))
            handTicks += 1
        }
        #expect(peer.outcome == nil, "peer never received the next hand")
        try await Task.sleep(for: .milliseconds(500))
        let hostHand2 = try #require(host.state)
        let peerHand2 = try #require(peer.state)
        #expect(hostHand2.seed == peerHand2.seed, "second hand seeds diverged")
        host.quitToMenu()
        peer.quitToMenu()
    }

    @Test("A dropped peer becomes a bot and the hand still finishes", .timeLimit(.minutes(5)))
    func peerDropFallsBackToBot() async throws {
        let (host, peer, renderers) = makeGame(seed: 99)
        defer { _ = renderers }

        // Let the table get moving, then yank the guest mid-hand.
        try await Task.sleep(for: .seconds(2))
        peer.quitToMenu()

        var ticks = 0
        while host.outcome == nil, ticks < 4000 {
            autoplay(host)
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }
        #expect(host.outcome != nil, "host hand never finished after the peer dropped")
        host.quitToMenu()
    }

    @Test("A host quit surfaces the end alert on the peer", .timeLimit(.minutes(1)))
    func hostQuitEndsPeer() async throws {
        let (host, peer, renderers) = makeGame(seed: 5)
        defer { _ = renderers }

        try await Task.sleep(for: .seconds(1))
        host.quitToMenu()
        var ticks = 0
        while peer.multiplayerEnded == nil, ticks < 200 {
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }
        #expect(peer.multiplayerEnded != nil, "peer never learned the host left")
        peer.quitToMenu()
    }

    @Test("A device not seated in the config never enters the game")
    func ghostSeatRejected() async throws {
        let (hostT, peerT) = LoopbackTransport.pair()
        // The config seats the host and three bots — the joining device is
        // absent (rejected joiner, or a hello that raced the host's Start).
        let config = GameConfig(
            seed: 1,
            difficultyRaw: Difficulty.normal.rawValue,
            seats: [
                .east: .peer(id: hostT.localPeerID, name: "Host"),
                .south: .bot(name: "A"),
                .west: .bot(name: "B"),
                .north: .bot(name: "C"),
            ]
        )
        let ghost = GameViewModel()
        let renderer = NullRenderer()
        ghost.attachRenderer(renderer)
        ghost.startMultiplayerGame(config: config, transport: peerT, isHost: false)
        // Without the guard this device would run the game with localSeat
        // defaulting to .east — the HOST's seat — and render its hand.
        #expect(ghost.state == nil, "unseated device must not start a game")
    }

    @Test("Forged responses for another seat are always rejected", .timeLimit(.minutes(5)))
    func forgedSeatProposalsRejected() async throws {
        let (hostT, peerT) = LoopbackTransport.pair()
        let config = makeConfig(hostID: hostT.localPeerID, peerID: peerT.localPeerID, seed: 314)
        let host = GameViewModel()
        let peer = GameViewModel()
        let renderers = [NullRenderer(), NullRenderer()]
        host.attachRenderer(renderers[0])
        peer.attachRenderer(renderers[1])
        host.selectSpeed(.fast)
        host.startMultiplayerGame(config: config, transport: hostT, isHost: true)
        peer.startMultiplayerGame(config: config, transport: peerT, isHost: false)

        // Count rejections arriving at the peer while preserving its normal
        // message handling.
        var forged = 0
        var rejections = 0
        let original = peerT.onMessage
        peerT.onMessage = { id, message in
            if case .rejected = message {
                rejections += 1
            }
            original?(id, message)
        }

        var ticks = 0
        while (host.outcome == nil || peer.outcome == nil), ticks < 4000 {
            autoplay(host)
            autoplay(peer)
            if ticks.isMultiple(of: 8), forged < 40 {
                // The guest (south) tries to answer for the WEST bot. Legal
                // per the engine whenever west hasn't answered an open claim
                // window — the host must still refuse it every single time,
                // because the payload seat isn't the sender's own.
                peerT.send(.propose(action: .respond(seat: .west, .pass), seq: 0), to: nil)
                forged += 1
            }
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }

        #expect(host.outcome != nil && peer.outcome != nil, "hand never finished")
        #expect(forged > 0)
        #expect(rejections >= forged, "a forged respond was accepted (\(rejections)/\(forged) rejected)")
        host.quitToMenu()
        peer.quitToMenu()
    }

    @Test("A dropped commit recovers via gap detection and resync", .timeLimit(.minutes(5)))
    func droppedCommitResyncs() async throws {
        let (hostT, peerT) = LoopbackTransport.pair()
        let lossyHost = LossyTransport(wrapping: hostT)
        // Swallow exactly one mid-hand commit: the peer sees a sequence gap on
        // the next one and must recover through resyncRequest → resync.
        var commitsSeen = 0
        lossyHost.shouldDrop = { message in
            if case .commit = message {
                commitsSeen += 1
                return commitsSeen == 5
            }
            return false
        }
        // Prove the repair path actually ran — final equality alone would
        // also pass if the lost commit happened not to matter.
        let peerWire = LossyTransport(wrapping: peerT)
        var resyncRequests = 0
        peerWire.onSend = { message in
            if case .resyncRequest = message { resyncRequests += 1 }
        }
        let config = makeConfig(hostID: hostT.localPeerID, peerID: peerT.localPeerID, seed: 777)
        let host = GameViewModel()
        let peer = GameViewModel()
        let renderers = [NullRenderer(), NullRenderer()]
        host.attachRenderer(renderers[0])
        peer.attachRenderer(renderers[1])
        host.selectSpeed(.fast)
        host.startMultiplayerGame(config: config, transport: lossyHost, isHost: true)
        peer.startMultiplayerGame(config: config, transport: peerWire, isHost: false)

        var ticks = 0
        while (host.outcome == nil || peer.outcome == nil), ticks < 4000 {
            autoplay(host)
            autoplay(peer)
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }

        #expect(lossyHost.droppedCount == 1, "the fault was never injected")
        #expect(resyncRequests >= 1, "the gap never triggered a resync")
        #expect(host.outcome != nil && peer.outcome != nil, "hand never finished after the drop")
        let hostState = try #require(host.state)
        let peerState = try #require(peer.state)
        #expect(MessageCodec.checksum(of: hostState) == MessageCodec.checksum(of: peerState))
        #expect(host.markers == peer.markers)
        host.quitToMenu()
        peer.quitToMenu()
    }

    @Test("A corrupted commit checksum triggers a resync that heals the peer", .timeLimit(.minutes(5)))
    func corruptedChecksumResyncs() async throws {
        let (host, peer, renderers, hostWire, peerWire) = makeObservedGame(seed: 6_174)
        defer { _ = renderers }
        // The 5th commit reaches the peer with a checksum that can't match
        // its (correct) post-apply state: NFR-07's mismatch path, distinct
        // from the sequence-gap path exercised by `droppedCommitResyncs`.
        var commitsSeen = 0
        var corrupted = 0
        hostWire.transform = { message in
            guard case .commit(let action, let seq, _) = message else { return message }
            commitsSeen += 1
            guard commitsSeen == 5 else { return message }
            corrupted += 1
            return .commit(action: action, seq: seq, checksum: "deadbeef")
        }
        var resyncRequests = 0
        peerWire.onSend = { message in
            if case .resyncRequest = message { resyncRequests += 1 }
        }

        var ticks = 0
        while (host.outcome == nil || peer.outcome == nil), ticks < 4000 {
            autoplay(host)
            autoplay(peer)
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }

        #expect(corrupted == 1, "the fault was never injected")
        #expect(resyncRequests >= 1, "checksum mismatch never triggered a resync")
        #expect(host.outcome != nil && peer.outcome != nil, "hand never finished after the mismatch")
        let hostState = try #require(host.state)
        let peerState = try #require(peer.state)
        #expect(MessageCodec.checksum(of: hostState) == MessageCodec.checksum(of: peerState))
        #expect(host.markers == peer.markers)
        #expect(host.outcome == peer.outcome)
        host.quitToMenu()
        peer.quitToMenu()
    }

    @Test("A dropped proposal unfreezes via the watchdog", .timeLimit(.minutes(5)))
    func droppedProposalWatchdog() async throws {
        let (hostT, peerT) = LoopbackTransport.pair()
        let lossyPeer = LossyTransport(wrapping: peerT)
        // Swallow the peer's first proposal: `awaitingCommit` locks its input
        // with no reply ever coming — only the watchdog can unfreeze it.
        var proposals = 0
        lossyPeer.shouldDrop = { message in
            if case .propose = message {
                proposals += 1
                return proposals == 1
            }
            return false
        }
        let config = makeConfig(hostID: hostT.localPeerID, peerID: lossyPeer.localPeerID, seed: 4242)
        let host = GameViewModel()
        let peer = GameViewModel()
        let renderers = [NullRenderer(), NullRenderer()]
        host.attachRenderer(renderers[0])
        peer.attachRenderer(renderers[1])
        host.selectSpeed(.fast)
        host.startMultiplayerGame(config: config, transport: hostT, isHost: true)
        peer.startMultiplayerGame(config: config, transport: lossyPeer, isHost: false)

        var ticks = 0
        while (host.outcome == nil || peer.outcome == nil), ticks < 6000 {
            autoplay(host)
            autoplay(peer)
            try await Task.sleep(for: .milliseconds(25))
            ticks += 1
        }

        #expect(lossyPeer.droppedCount == 1, "the fault was never injected")
        #expect(host.outcome != nil && peer.outcome != nil, "peer stayed frozen after its proposal was lost")
        host.quitToMenu()
        peer.quitToMenu()
    }
}
