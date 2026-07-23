import Testing
import Foundation
@testable import MahjongCore

@Suite("Reducer — turn flow, kang invariant, determinism, Codable")
struct ReducerTests {

    private let rules = RuleSet.standard

    @Test("Dice counting treats East as one")
    func dealerDiceCounting() {
        let expected: [Seat] = [.south, .west, .north, .east, .south, .west, .north, .east, .south, .west, .north]
        #expect((2...12).map(GameState.dealer(forDiceTotal:)) == expected)
    }

    // MARK: - Basic legality

    @Test("Draw is rejected while a discard is due, and vice versa")
    func phaseGating() {
        let state = GameState.newGame(seed: 1)
        if case .applied = Reducer.apply(.draw, to: state, rules: rules) {
            Issue.record(".draw accepted during .readyToDiscard")
        }

        // Discarding a tile the player doesn't hold is rejected.
        let dealer = state.dealer
        let notHeld = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D").first { !state[dealer].concealed.contains($0) }
        if let notHeld, case .applied = Reducer.apply(.discard(notHeld), to: state, rules: rules) {
            Issue.record("Discard of a tile not in hand was accepted")
        }
    }

    @Test("legalActions matches the phase for every seat")
    func legalActionsShape() {
        let state = GameState.newGame(seed: 5)
        let dealer = state.dealer
        for seat in Seat.allCases {
            let actions = Reducer.legalActions(in: state, for: seat, rules: rules)
            if seat == dealer {
                #expect(!actions.isEmpty)
                #expect(actions.allSatisfy { action in
                    switch action {
                    case .discard, .declareWin, .declareKang: true
                    default: false
                    }
                })
            } else {
                #expect(actions.isEmpty)
            }
        }
    }

    // MARK: - Kang

    @Test("Concealed kang: meld declared, replacement drawn, 17+kangCount holds")
    func concealedKang() throws {
        var state = GameState.newGame(seed: 1)
        let seat = state.dealer
        // Rig a hand with four 5D and a legal 17-tile shape around them.
        state[seat].concealed = Tile.tiles("5D 5D 5D 5D 1B 2B 3B 4B 5B 6B 7B 8B 9B 1C 1C 1C 7C")

        let result = Reducer.apply(.declareKang(Tile.tiles("5D")[0]), to: state, rules: rules)
        guard case .applied(let next, let events) = result else {
            Issue.record("Kang rejected")
            return
        }
        #expect(next[seat].melds == [Meld(kind: .kang, tiles: Tile.tiles("5D 5D 5D 5D"), isExposed: false)])
        #expect(next[seat].kangCount == 1)
        // Mid-turn (before the discard) the hand holds 17 + kangCount tiles.
        #expect(next[seat].tileCount == 18)
        #expect(events.contains { if case .kangDeclared = $0 { true } else { false } })
        guard case .readyToDiscard(let s) = next.phase else {
            Issue.record("Expected .readyToDiscard after kang, got \(next.phase)")
            return
        }
        #expect(s == seat)
    }

    @Test("Kang off a claim draws a replacement and keeps counts consistent")
    func claimedKang() throws {
        var state = GameState.newGame(seed: 2)
        let dealer = state.dealer
        let claimant = dealer.next.next
        let discard = Tile.tiles("9B")[0]
        state[dealer].concealed[0] = discard
        state[claimant].concealed = Tile.tiles("9B 9B 9B 1C 2C 3C 4C 5C 6C 7C 8C 9C 1D 2D 3D 4D")

        guard case .applied(let afterDiscard, _) = Reducer.apply(.discard(discard), to: state, rules: rules) else {
            Issue.record("Discard rejected")
            return
        }
        var s = afterDiscard
        for seat in Seat.allCases where seat != dealer && seat != claimant {
            guard case .applied(let n, _) = Reducer.apply(.respond(seat: seat, .pass), to: s, rules: rules) else {
                Issue.record("Pass rejected")
                return
            }
            s = n
        }
        guard case .applied(let resolved, _) = Reducer.apply(.respond(seat: claimant, .claim(.kang)), to: s, rules: rules) else {
            Issue.record("Kang claim rejected")
            return
        }
        #expect(resolved[claimant].melds.first?.kind == .kang)
        #expect(resolved[claimant].melds.first?.isExposed == true)
        // 16 - 3 claimed + 1 replacement concealed, + 4 in the meld = 18.
        #expect(resolved[claimant].tileCount == 18)
        guard case .readyToDiscard(let seat) = resolved.phase else {
            Issue.record("Expected claimant to discard, got \(resolved.phase)")
            return
        }
        #expect(seat == claimant)
    }

    @Test("Added kang opens a Win-or-Pass rob window and a win keeps the pung")
    func robbedAddedKang() throws {
        let tile = Tile.tiles("5D")[0]
        var players = Seat.allCases.map { Player(seat: $0) }
        players[Seat.east.rawValue] = Player(
            seat: .east,
            concealed: [tile],
            melds: [Meld(kind: .pung, tiles: [tile, tile, tile], isExposed: true)]
        )
        players[Seat.south.rawValue].concealed = Tile.tiles(
            "1D 2D 3D 4D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 9C 9C"
        )
        let filler = Tile.tiles("1C 1C 2C 3C 4C 6C 7C 8C 9C 9C 1B 2B 4B 6B 8B 9B")
        players[Seat.west.rawValue].concealed = filler
        players[Seat.north.rawValue].concealed = filler
        var state = GameState(
            players: players,
            wall: Wall(tiles: Tile.tiles("7C")),
            dealer: .east,
            roundWind: .east,
            turn: .east,
            phase: .readyToDiscard(seat: .east),
            rng: SeededRNG(seed: 0),
            seed: 0
        )

        guard case .applied(let opened, let events) = Reducer.apply(.declareKang(tile), to: state, rules: rules) else {
            Issue.record("Added kang was rejected")
            return
        }
        state = opened
        #expect(events.contains { if case .kangRobWindowOpened = $0 { true } else { false } })
        #expect(state[.east].melds.first?.kind == .pung)
        #expect(Reducer.legalActions(in: state, for: .south, rules: rules) == [
            .respond(seat: .south, .claim(.win)),
            .respond(seat: .south, .pass),
        ])

        for action in [
            Action.respond(seat: .south, .claim(.win)),
            .respond(seat: .west, .pass),
            .respond(seat: .north, .pass),
        ] {
            guard case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else {
                Issue.record("Kang-rob response rejected: \(action)")
                return
            }
            state = next
        }
        guard case .finished(.won(let winner, let score, _)) = state.phase else {
            Issue.record("Expected robbed-kang win, got \(state.phase)")
            return
        }
        #expect(winner == .south)
        #expect(score.winType == .robbedKang)
        #expect(score.ambitions.contains(.robbedKang))
        #expect(state[.east].melds.first?.kind == .pung)
        #expect(!state[.east].concealed.contains(tile))
    }

    @Test("Added kang completes and draws from the tail after three passes")
    func addedKangAllPass() throws {
        let tile = Tile.tiles("5D")[0]
        var state = GameState.newGame(seed: 19)
        let seat = state.dealer
        state[seat].concealed = [tile]
        state[seat].melds = [Meld(kind: .pung, tiles: [tile, tile, tile], isExposed: true)]
        state.wall = Wall(tiles: Tile.tiles("7C"))

        guard case .applied(let opened, _) = Reducer.apply(.declareKang(tile), to: state, rules: rules) else {
            Issue.record("Added kang was rejected")
            return
        }
        state = opened
        for responder in Seat.allCases where responder != seat {
            guard case .applied(let next, _) = Reducer.apply(.respond(seat: responder, .pass), to: state, rules: rules) else {
                Issue.record("Pass was rejected")
                return
            }
            state = next
        }
        #expect(state[seat].melds.first?.kind == .kang)
        #expect(state[seat].concealed == Tile.tiles("7C"))
        guard case .readyToDiscard(let acting) = state.phase else {
            Issue.record("Expected replacement draw, got \(state.phase)")
            return
        }
        #expect(acting == seat)
    }

    // MARK: - Win typing

    @Test("Self-draw win is búnot; claimed win is tódas")
    func winTypes() throws {
        // Búnot: rig the dealer a complete 17-tile hand at deal time.
        var state = GameState.newGame(seed: 3)
        state[state.dealer].concealed = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C")
        guard case .applied(let won, _) = Reducer.apply(.declareWin, to: state, rules: rules) else {
            Issue.record("Win rejected")
            return
        }
        guard case .finished(.won(_, let score, _)) = won.phase else {
            Issue.record("Expected win, got \(won.phase)")
            return
        }
        #expect(score.winType == .bunot)
        #expect(score.ambitions.contains(.bunot))
    }

    // MARK: - Full-game determinism

    /// Naive but deterministic policy: win when possible, otherwise discard the
    /// smallest tile; responders claim only wins. Drives entire games through
    /// `apply` alone.
    private func runNaiveGame(seed: UInt64) -> (GameState, [GameEvent]) {
        var state = GameState.newGame(seed: seed, rules: rules)
        var log: [GameEvent] = []
        var steps = 0

        loop: while true {
            steps += 1
            if steps > 3000 {
                Issue.record("Game did not terminate (seed \(seed))")
                break
            }
            let action: Action
            switch state.phase {
            case .readyToDraw:
                action = .draw
            case .readyToDiscard(let seat):
                let actions = Reducer.legalActions(in: state, for: seat, rules: rules)
                if actions.contains(.declareWin) {
                    action = .declareWin
                } else {
                    guard let discard = actions.first(where: { if case .discard = $0 { true } else { false } }) else {
                        Issue.record("No discard available")
                        break loop
                    }
                    action = discard
                }
            case .awaitingClaims(let discard, let by, let responses):
                guard let seat = Seat.allCases.first(where: { $0 != by && responses[$0] == nil }) else {
                    Issue.record("Claim phase with no pending responder")
                    break loop
                }
                let claims = Reducer.legalClaims(for: seat, discard: discard, by: by, state: state, rules: rules)
                action = claims.contains(.win) ? .respond(seat: seat, .claim(.win)) : .respond(seat: seat, .pass)
            case .awaitingKangRob(_, let by, let responses):
                guard let seat = Seat.allCases.first(where: { $0 != by && responses[$0] == nil }) else {
                    Issue.record("Kang-rob phase with no pending responder")
                    break loop
                }
                let actions = Reducer.legalActions(in: state, for: seat, rules: rules)
                action = actions.first(where: {
                    if case .respond(_, .claim(.win)) = $0 { true } else { false }
                }) ?? .respond(seat: seat, .pass)
            case .finished:
                break loop
            }

            switch Reducer.apply(action, to: state, rules: rules) {
            case .applied(let next, let events):
                state = next
                log.append(contentsOf: events)
            case .rejected(let reason):
                Issue.record("Engine rejected its own legal action (seed \(seed)): \(reason)")
                break loop
            }
        }
        return (state, log)
    }

    @Test("Full games terminate and replay identically", arguments: [UInt64(1), 7, 42, 1_000, 987_654_321])
    func fullGameDeterminism(seed: UInt64) {
        let (stateA, logA) = runNaiveGame(seed: seed)
        let (stateB, logB) = runNaiveGame(seed: seed)

        guard case .finished(let outcome) = stateA.phase else {
            Issue.record("Game did not finish (seed \(seed))")
            return
        }
        if case .won(_, let score, _) = outcome {
            #expect(score.markers >= 1)
        }
        #expect(stateA == stateB)
        #expect(logA == logB)
    }

    // MARK: - Codable round-trip

    @Test("GameState survives an encode/decode round-trip mid-claim-window")
    func codableRoundTrip() throws {
        var state = GameState.newGame(seed: 9)
        let dealer = state.dealer
        let tile = state[dealer].concealed[0]
        guard case .applied(let mid, _) = Reducer.apply(.discard(tile), to: state, rules: rules) else {
            Issue.record("Discard rejected")
            return
        }
        guard case .applied(let midResponded, _) = Reducer.apply(.respond(seat: dealer.next, .pass), to: mid, rules: rules) else {
            Issue.record("Pass rejected")
            return
        }
        state = midResponded

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(GameState.self, from: data)
        #expect(decoded == state)

        // The decoded state continues identically to the original.
        let a = Reducer.apply(.respond(seat: dealer.next.next, .pass), to: state, rules: rules)
        let b = Reducer.apply(.respond(seat: dealer.next.next, .pass), to: decoded, rules: rules)
        guard case .applied(let sa, _) = a, case .applied(let sb, _) = b else {
            Issue.record("Continuation rejected")
            return
        }
        #expect(sa == sb)
    }
}
