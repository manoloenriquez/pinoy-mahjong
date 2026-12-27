import Testing
@testable import MahjongAI
@testable import MahjongCore

@Suite("Coach — legal, deterministic, sensibly reasoned advice")
struct CoachTests {

    private let rules = RuleSet.standard

    /// The app refuses to resume a save that fails this check, so it must
    /// accept every position a real game can be saved in.
    @Test("Every position of real games passes save validation")
    func realGamesAreWellFormed() {
        let bot = BotPlayer(aggressiveness: 1, skill: 1)
        var claimsSeen = 0
        var robsSeen = 0
        for seed: UInt64 in 1...60 {
            var state = GameState.newGame(seed: seed, rules: rules)
            while let seat = GameRunner.actingSeat(in: state) {
                guard let action = bot.decide(state: state, seat: seat, rules: rules),
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else {
                    Issue.record("seed \(seed) stopped in \(state.phase)")
                    return
                }
                state = next
                switch state.phase {
                case .awaitingClaims(_, _, let responses) where responses.values.contains { $0 != .pass }: claimsSeen += 1
                case .awaitingKangRob: robsSeen += 1
                default: break
                }
                if !state.isWellFormed(rules: rules) {
                    Issue.record("seed \(seed) rejected in \(state.phase)")
                    return
                }
            }
        }
        #expect(claimsSeen > 0, "no window with a submitted claim was checked")
        #expect(robsSeen > 0, "no rob-the-kang window was checked")
    }

    @Test("Advice always maps to a legal action across seeded games")
    func adviceIsAlwaysLegal() {
        let bots: [Seat: BotPlayer] = Dictionary(uniqueKeysWithValues: Seat.allCases.map { ($0, BotPlayer()) })
        for seed: UInt64 in 1...10 {
            var state = GameState.newGame(seed: seed, rules: rules)
            var steps = 0
            while steps < 600 {
                steps += 1
                guard let seat = GameRunner.actingSeat(in: state) else { break }

                if let advice = Coach.advise(state: state, seat: seat, rules: rules) {
                    let legal = Reducer.legalActions(in: state, for: seat, rules: rules)
                    if !legal.contains(advice.action(for: seat)) {
                        Issue.record("Illegal advice \(advice.move) (seed \(seed))")
                        return
                    }
                }

                guard let action = bots[seat]?.decide(state: state, seat: seat, rules: rules),
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
            if case .finished = state.phase { continue }
        }
    }

    @Test("A complete hand is advised to declare the win")
    func advisesWin() throws {
        var state = GameState.newGame(seed: 3, rules: rules)
        let dealer = state.dealer
        state[dealer].concealed = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C")
        let advice = try #require(Coach.advise(state: state, seat: dealer, rules: rules))
        #expect(advice.move == .declareWin)
        #expect(advice.rationale.contains(.winningHand))
    }

    @Test("An isolated tile is the recommended discard, with the reason attached")
    func advisesIsolatedDiscard() throws {
        var state = GameState.newGame(seed: 1, rules: rules)
        let dealer = state.dealer
        // Four near-sets plus a pair — and one 9C with nothing near it.
        state[dealer].concealed = Tile.tiles("1D 2D 3D 4D 5D 6D 1B 2B 3B 4B 5B 6B 1C 1C 2C 3C 9C")
        let advice = try #require(Coach.advise(state: state, seat: dealer, rules: rules))
        #expect(advice.move == .discard(Tile.tiles("9C")[0]))
        #expect(advice.rationale.contains(.isolatedTile))
        #expect(advice.rationale.contains(.terminalTile))
    }

    @Test("A discard that leaves one tile to win names the winning tiles")
    func advisesWaits() throws {
        var state = GameState.newGame(seed: 1, rules: rules)
        let dealer = state.dealer
        // Four sets + 7C pair + 4D 5D (waits 3D/6D) + stray 9B to throw.
        state[dealer].concealed = Tile.tiles("1D 2D 3D 1B 2B 3B 4B 5B 6B 1C 2C 3C 7C 7C 4D 5D 9B")
        let advice = try #require(Coach.advise(state: state, seat: dealer, rules: rules))
        #expect(advice.move == .discard(Tile.tiles("9B")[0]))
        let waits = advice.rationale.compactMap { fact -> [Tile]? in
            if case .waitingOn(let tiles, _) = fact { tiles } else { nil }
        }.first
        #expect(waits == Tile.tiles("3D 6D"))
        if case .waitingOn(_, let unseen)? = advice.rationale.first(where: { if case .waitingOn = $0 { true } else { false } }) {
            // Own 3D is visible to us; at most 3 + 4 copies remain unseen.
            #expect(unseen <= 7 && unseen > 0)
        }
    }

    @Test("Tiles already all visible are never promised as a wait")
    func deadWaits() throws {
        func waits(exhausting notation: String) throws -> [CoachAdvice.Rationale] {
            var state = GameState.newGame(seed: 1, rules: rules)
            let dealer = state.dealer
            // Waits on 3D/6D; one 3D is already in hand.
            state[dealer].concealed = Tile.tiles("1D 2D 3D 1B 2B 3B 4B 5B 6B 1C 2C 3C 7C 7C 4D 5D 9B")
            let other = Seat.allCases.first { $0 != dealer }!
            state[other].discards = Tile.tiles(notation)
            return try #require(Coach.advise(state: state, seat: dealer, rules: rules)).rationale
        }
        let half = try waits(exhausting: "3D 3D 3D")
        #expect(half.contains(.waitingOn(Tile.tiles("6D"), unseen: 4)))
        let dead = try waits(exhausting: "3D 3D 3D 6D 6D 6D 6D")
        #expect(!dead.contains { if case .waitingOn = $0 { true } else { false } })
        #expect(dead.contains(.deadWait(Tile.tiles("3D 6D"))))
    }

    @Test("Claim advice: take a pung that helps, pass a chow that doesn't")
    func claimAdvice() throws {
        // Fixture mid-claim-window, mirroring ClaimPriorityTests' shape.
        func claimState(discard: Tile, hand: String, seat: Seat) -> GameState {
            var players = Seat.allCases.map { Player(seat: $0) }
            for s in Seat.allCases where s != .east {
                players[s.rawValue].concealed = Tile.tiles("1C 2C 3C 4C 5C 6C 7C 8C 9C 1B 2B 4B 6B 8B 9B 5D")
            }
            players[seat.rawValue].concealed = Tile.tiles(hand)
            return GameState(
                players: players,
                wall: Wall(tiles: Tile.tiles("3C 3C 6C")),
                dealer: .east,
                roundWind: .east,
                turn: .east,
                phase: .awaitingClaims(discard: discard, by: .east, responses: [:]),
                rng: SeededRNG(seed: 0),
                seed: 0
            )
        }

        // South: four complete runs + a 9C pair + two inert floaters (1C, 4C).
        // Punging the discarded 9C banks the fifth set (distance 2 → 1).
        let pungState = claimState(
            discard: Tile.tiles("9C")[0],
            hand: "1B 2B 3B 7B 8B 9B 1D 2D 3D 7D 8D 9D 9C 9C 1C 4C",
            seat: .south
        )
        let pungAdvice = try #require(Coach.advise(state: pungState, seat: .south, rules: rules))
        #expect(pungAdvice.move == .claim(.pung))
        #expect(pungAdvice.rationale.contains(.completesSet(.pung)))

        // South could chow the 5B, but its hand is already four complete runs
        // + a pair + a complete 4-5-6 Sticks — breaking nothing helps, so the
        // coach should pass.
        let chowState = claimState(
            discard: Tile.tiles("5B")[0],
            hand: "4B 5B 6B 1D 2D 3D 4D 5D 6D 7D 8D 9D 1C 2C 3C 9C",
            seat: .south
        )
        let chowAdvice = try #require(Coach.advise(state: chowState, seat: .south, rules: rules))
        if case .pass = chowAdvice.move {
            #expect(chowAdvice.rationale.contains { if case .claimDoesNotHelp = $0 { true } else { false } })
        } else {
            Issue.record("Expected pass, got \(chowAdvice.move)")
        }
    }

    @Test("Advice is deterministic for the same state")
    func deterministicAdvice() {
        let state = GameState.newGame(seed: 42, rules: rules)
        let dealer = state.dealer
        let a = Coach.advise(state: state, seat: dealer, rules: rules)
        let b = Coach.advise(state: state, seat: dealer, rules: rules)
        #expect(a == b)
        #expect(a != nil)
    }
}
