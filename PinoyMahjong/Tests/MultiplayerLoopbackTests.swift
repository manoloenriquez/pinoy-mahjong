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
    func sync(_ state: GameState, selected: Tile?) {}
    func updateDisplay(_ display: BoardDisplay) {}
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
        host.renderer = renderers[0]
        peer.renderer = renderers[1]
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

    @Test("A full hand converges on both devices", .timeLimit(.minutes(5)))
    func fullHandConverges() async throws {
        let (host, peer, renderers) = makeGame(seed: 20_260_722)
        defer { _ = renderers }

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
}
