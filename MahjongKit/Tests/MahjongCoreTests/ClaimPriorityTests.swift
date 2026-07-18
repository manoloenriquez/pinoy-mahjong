import Testing
@testable import MahjongCore

@Suite("Claim priority — win > pung/kang > chow, chow only from the left")
struct ClaimPriorityTests {

    /// Builds a state frozen mid-claim-window. Seats without an explicit hand
    /// get inert filler that can't accidentally win.
    private func claimState(discard: Tile, by: Seat = .east, hands: [Seat: String]) -> GameState {
        var players = Seat.allCases.map { Player(seat: $0) }
        let filler = "1C 1C 2C 3C 4C 5C 6C 8C 9C 9C 1B 2B 4B 6B 8B 9B"
        for seat in Seat.allCases where seat != by {
            players[seat.rawValue].concealed = Tile.tiles(hands[seat] ?? filler)
        }
        players[by.rawValue].concealed = Tile.tiles("1D 2D 4D 5D 7D 8D 1B 2B 4B 5B 7B 8B 1C 2C 4C 5C")
        return GameState(
            players: players,
            wall: Wall(tiles: Tile.tiles("3C 3C 6C 6C 7C 7C")),
            dealer: by,
            roundWind: .east,
            turn: by,
            phase: .awaitingClaims(discard: discard, by: by, responses: [:]),
            rng: SeededRNG(seed: 0),
            seed: 0
        )
    }

    private func applyOrFail(_ action: Action, _ state: GameState) throws -> GameState {
        switch Reducer.apply(action, to: state, rules: .standard) {
        case .applied(let next, _): return next
        case .rejected(let reason):
            Issue.record("Unexpected rejection: \(reason)")
            throw TestError.rejected
        }
    }

    private enum TestError: Error { case rejected }

    // West is one tile (9D) from winning: 1D pung, 2D3D4D, 5B6B7B, 9C pung, 7D8D+9D, pair 3C.
    private let winWaitingHand = "1D 1D 1D 2D 3D 4D 5B 6B 7B 9C 9C 9C 7D 8D 3C 3C"

    @Test("Win claim beats pung claim on the same discard")
    func winBeatsPung() throws {
        var state = claimState(discard: Tile.tiles("9D")[0], hands: [
            .south: "9D 9D 1C 2C 3C 4C 5C 6C 7C 8C 9C 1B 2B 3B 4B 5B",
            .west: winWaitingHand,
        ])
        state = try applyOrFail(.respond(seat: .south, .claim(.pung)), state)
        // Not resolved until all three non-discarders respond.
        guard case .awaitingClaims = state.phase else {
            Issue.record("Resolved early: \(state.phase)")
            return
        }
        state = try applyOrFail(.respond(seat: .west, .claim(.win)), state)
        state = try applyOrFail(.respond(seat: .north, .pass), state)

        guard case .finished(.won(let winner, let score, _)) = state.phase else {
            Issue.record("Expected a win, got \(state.phase)")
            return
        }
        #expect(winner == .west)
        #expect(score.winType == .todas)
        #expect(score.ambitions.contains(.todas))
        // South's pung claim must not have touched its hand.
        #expect(state[.south].concealed.count == 16)
        #expect(state[.south].melds.isEmpty)
    }

    @Test("Two win claims: nearer seat after the discarder takes it")
    func winTieBreakByProximity() throws {
        let southWaiting = "1B 1B 1B 2B 3B 4B 5C 6C 7C 5D 5D 5D 7D 8D 2C 2C"
        var state = claimState(discard: Tile.tiles("9D")[0], hands: [
            .south: southWaiting,
            .west: winWaitingHand,
        ])
        state = try applyOrFail(.respond(seat: .west, .claim(.win)), state)
        state = try applyOrFail(.respond(seat: .south, .claim(.win)), state)
        state = try applyOrFail(.respond(seat: .north, .pass), state)

        guard case .finished(.won(let winner, _, _)) = state.phase else {
            Issue.record("Expected a win, got \(state.phase)")
            return
        }
        // South is 1 seat after East, West is 2 — South wins the tie.
        #expect(winner == .south)
    }

    @Test("Pung claim beats chow claim")
    func pungBeatsChow() throws {
        var state = claimState(discard: Tile.tiles("5B")[0], hands: [
            .south: "4B 6B 1C 2C 3C 4C 5C 6C 7C 8C 9C 1D 2D 3D 4D 5D",
            .west: "5B 5B 1C 2C 3C 4C 5C 6C 7C 8C 9C 1D 2D 3D 4D 5D",
        ])
        state = try applyOrFail(.respond(seat: .south, .claim(.chow(Tile.tiles("4B")[0], Tile.tiles("6B")[0]))), state)
        state = try applyOrFail(.respond(seat: .west, .claim(.pung)), state)
        state = try applyOrFail(.respond(seat: .north, .pass), state)

        guard case .readyToDiscard(let seat) = state.phase else {
            Issue.record("Expected .readyToDiscard, got \(state.phase)")
            return
        }
        #expect(seat == .west)
        #expect(state.turn == .west)
        #expect(state[.west].melds == [Meld(kind: .pung, tiles: Tile.tiles("5B 5B 5B"), isExposed: true)])
        #expect(state[.west].concealed.count == 14)
        // South keeps its tiles; the chow lost.
        #expect(state[.south].concealed.count == 16)
        #expect(state[.south].melds.isEmpty)
    }

    @Test("Chow is only claimable by the discarder's successor")
    func chowOnlyFromLeft() {
        let state = claimState(discard: Tile.tiles("5B")[0], hands: [
            .north: "4B 6B 1C 2C 3C 4C 5C 6C 7C 8C 9C 1D 2D 3D 4D 5D",
        ])
        // North is not East's successor — the claim must be rejected outright.
        let result = Reducer.apply(
            .respond(seat: .north, .claim(.chow(Tile.tiles("4B")[0], Tile.tiles("6B")[0]))),
            to: state,
            rules: .standard
        )
        guard case .rejected = result else {
            Issue.record("Illegal chow was accepted")
            return
        }
        // And the engine never offers it.
        let claims = Reducer.legalClaims(for: .north, discard: Tile.tiles("5B")[0], by: .east, state: state, rules: .standard)
        #expect(!claims.contains { if case .chow = $0 { true } else { false } })
    }

    @Test("Successor's chow claim succeeds when unopposed")
    func chowFromLeftSucceeds() throws {
        var state = claimState(discard: Tile.tiles("5B")[0], hands: [
            .south: "4B 6B 1C 2C 3C 4C 5C 6C 7C 8C 9C 1D 2D 3D 4D 5D",
        ])
        state = try applyOrFail(.respond(seat: .south, .claim(.chow(Tile.tiles("4B")[0], Tile.tiles("6B")[0]))), state)
        state = try applyOrFail(.respond(seat: .west, .pass), state)
        state = try applyOrFail(.respond(seat: .north, .pass), state)

        guard case .readyToDiscard(let seat) = state.phase else {
            Issue.record("Expected .readyToDiscard, got \(state.phase)")
            return
        }
        #expect(seat == .south)
        #expect(state[.south].melds == [Meld(kind: .chow, tiles: Tile.tiles("4B 5B 6B"), isExposed: true)])
        #expect(state[.south].concealed.count == 14)
    }

    @Test("No claims: discard settles and play passes to the successor")
    func noClaimsAdvancesTurn() throws {
        let discard = Tile.tiles("5B")[0]
        var state = claimState(discard: discard, hands: [:])
        state = try applyOrFail(.respond(seat: .south, .pass), state)
        state = try applyOrFail(.respond(seat: .west, .pass), state)
        state = try applyOrFail(.respond(seat: .north, .pass), state)

        guard case .readyToDraw(let seat) = state.phase else {
            Issue.record("Expected .readyToDraw, got \(state.phase)")
            return
        }
        #expect(seat == .south)
        #expect(state.turn == .south)
        #expect(state[.east].discards == [discard])
    }

    @Test("Discarder and double-responders are rejected")
    func responderValidation() throws {
        var state = claimState(discard: Tile.tiles("5B")[0], hands: [:])
        if case .applied = Reducer.apply(.respond(seat: .east, .pass), to: state, rules: .standard) {
            Issue.record("Discarder was allowed to respond")
        }
        state = try applyOrFail(.respond(seat: .south, .pass), state)
        if case .applied = Reducer.apply(.respond(seat: .south, .pass), to: state, rules: .standard) {
            Issue.record("Double response was allowed")
        }
    }
}
