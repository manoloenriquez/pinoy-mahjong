import Testing
@testable import MahjongCore

// Rules defects fixed in the October 2026 launch review (docs/GAME_RULES.md):
// wins score their best reading, and kang needs a replacement tile.

@Suite("Launch rules — best-scoring decomposition and empty-wall kang")
struct LaunchRulesTests {

    private let rules = RuleSet.standard

    /// 1-1-1 2-2-2 3-3-3 Balls reads as three pungs OR three 1-2-3 chows.
    /// With two more chows and a pair, the chow reading is All Chow (+1).
    private let ambiguousAllChow = "1D 1D 1D 2D 2D 2D 3D 3D 3D 4B 5B 6B 7C 8C 9C 5D 5D"

    private func winState(concealed: String, lastTileFromWall: Bool = true) -> (GameState, Seat) {
        var state = GameState.newGame(seed: 7, rules: rules)
        let seat = state.dealer
        state[seat].concealed = Tile.tiles(concealed)
        state[seat].melds = []
        state[seat].flowerCount = 1
        state.lastTileFromWall = lastTileFromWall
        return (state, seat)
    }

    // MARK: - Decomposition enumeration

    @Test("allDecompositions lists both readings, first equals decompose()")
    func enumeratesReadings() throws {
        let tiles = Tile.tiles(ambiguousAllChow)
        let all = WinDetector.allDecompositions(concealed: tiles, melds: [])
        #expect(all.count >= 2)
        #expect(all.first == WinDetector.decompose(concealed: tiles, melds: []))
        #expect(all.contains { $0.sets.allSatisfy { $0.kind == .chow } })
        #expect(all.contains { $0.sets.filter { $0.kind == .pung }.count == 3 })
    }

    @Test("Non-winning hands have no readings")
    func noReadings() {
        let tiles = Tile.tiles("1D 1D 1D 2D 2D 2D 3D 3D 3D 4B 5B 6B 7C 8C 9C 5D 6D")
        #expect(WinDetector.allDecompositions(concealed: tiles, melds: []).isEmpty)
    }

    @Test("Scoring.best keeps the higher-marker reading")
    func bestPicksAllChow() throws {
        let best = try #require(Scoring.best(
            concealed: Tile.tiles(ambiguousAllChow),
            melds: [],
            context: AmbitionContext(winType: .todas, flowerCount: 1),
            rules: rules
        ))
        #expect(best.score.ambitions.contains(.allChow))
        // tódas 1 + all chow 1 + all up 1
        #expect(best.score.markers == 3)
        #expect(best.decomposition.sets.allSatisfy { $0.kind == .chow })
    }

    @Test("Ties keep the detector's first reading (deterministic)")
    func tieKeepsFirst() throws {
        // Unambiguous hand: exactly one reading, so best == decompose().
        let tiles = Tile.tiles("1D 2D 3D 4D 5D 6D 7B 8B 9B 1B 2B 3B 4C 5C 6C 7C 7C")
        let context = AmbitionContext(winType: .bunot, flowerCount: 0)
        let best = try #require(Scoring.best(concealed: tiles, melds: [], context: context, rules: rules))
        #expect(best.decomposition == WinDetector.decompose(concealed: tiles, melds: []))
        let again = try #require(Scoring.best(concealed: tiles, melds: [], context: context, rules: rules))
        #expect(again.decomposition == best.decomposition)
    }

    // MARK: - Every win path uses the best reading

    @Test("Búnot (declareWin) stores the best reading in the outcome")
    func bunotPath() throws {
        let (state, seat) = winState(concealed: ambiguousAllChow, lastTileFromWall: true)
        guard case .applied(let next, _) = Reducer.apply(.declareWin, to: state, rules: rules),
              case .finished(.won(let winner, let score, let decomposition)) = next.phase else {
            Issue.record("declareWin did not finish the hand")
            return
        }
        #expect(winner == seat)
        #expect(score.winType == .bunot)
        #expect(score.ambitions.contains(.allChow))
        #expect(decomposition.sets.allSatisfy { $0.kind == .chow })
    }

    @Test("Tódas (claimed discard) stores the best reading in the outcome")
    func todasPath() throws {
        var state = GameState.newGame(seed: 7, rules: rules)
        let discarder = Seat.east
        let claimant = Seat.south
        // Claimant waits on 5D for the pair; the discard completes the hand.
        state[claimant].concealed = Tile.tiles("1D 1D 1D 2D 2D 2D 3D 3D 3D 4B 5B 6B 7C 8C 9C 5D")
        state[claimant].melds = []
        state[claimant].flowerCount = 1
        let discard = Tile.tiles("5D")[0]
        state.phase = .awaitingClaims(discard: discard, by: discarder, responses: [:])
        state.turn = discarder

        var current = state
        for seat in [Seat.south, .west, .north] {
            let response: ClaimResponse = seat == claimant ? .claim(.win) : .pass
            guard case .applied(let next, _) = Reducer.apply(.respond(seat: seat, response), to: current, rules: rules) else {
                Issue.record("response rejected for \(seat)")
                return
            }
            current = next
        }
        guard case .finished(.won(let winner, let score, let decomposition)) = current.phase else {
            Issue.record("claim did not finish the hand")
            return
        }
        #expect(winner == claimant)
        #expect(score.winType == .todas)
        #expect(score.ambitions.contains(.allChow))
        #expect(decomposition.sets.allSatisfy { $0.kind == .chow })
    }

    /// docs/GAME_RULES.md §5: choosing Pung on a tile that also wins keeps the
    /// win available, at the price of an exposed set (no All Up).
    @Test("Winning after a Pung that completed the hand scores as an exposed tódas")
    func winAfterCompletingPung() throws {
        func outcome(claiming claim: Claim) throws -> Score {
            var state = GameState.newGame(seed: 7, rules: rules)
            state[.south].concealed = Tile.tiles("5D 5D 1B 2B 3B 4B 5B 6B 7B 8B 9B 1C 2C 3C 9C 9C")
            state[.south].flowerCount = 1
            state.phase = .awaitingClaims(discard: Tile.tiles("5D")[0], by: .east, responses: [:])
            state.turn = .east
            for seat in [Seat.south, .west, .north] {
                guard case .applied(let next, _) = Reducer.apply(
                    .respond(seat: seat, seat == .south ? .claim(claim) : .pass), to: state, rules: rules
                ) else { throw SetupError.rejected }
                state = next
            }
            if claim == .pung {
                #expect(Reducer.legalActions(in: state, for: .south, rules: rules).contains(.declareWin))
                guard case .applied(let next, _) = Reducer.apply(.declareWin, to: state, rules: rules) else {
                    throw SetupError.rejected
                }
                state = next
            }
            guard case .finished(.won(let winner, let score, _)) = state.phase else { throw SetupError.rejected }
            #expect(winner == .south)
            return score
        }
        let direct = try outcome(claiming: .win)
        let viaPung = try outcome(claiming: .pung)
        #expect(direct.winType == .todas)
        #expect(viaPung.winType == .todas)
        #expect(direct.ambitions.contains(.allUp))
        #expect(!viaPung.ambitions.contains(.allUp))
        #expect(direct.markers > viaPung.markers)
    }

    private enum SetupError: Error { case rejected }

    @Test("Real games stay well formed; damaged states do not pass")
    func wellFormed() {
        for seed: UInt64 in 1...20 {
            #expect(GameState.newGame(seed: seed, rules: rules).isWellFormed())
        }
        let good = GameState.newGame(seed: 1, rules: rules)
        var badRank = good
        badRank[.east].concealed[0] = .suited(.dots, 10)
        #expect(!badRank.isWellFormed())
        var shortMeld = good
        shortMeld[.west].melds = [Meld(kind: .kang, tiles: Tile.tiles("1D 1D 1D"), isExposed: true)]
        #expect(!shortMeld.isWellFormed())
        var allAnswered = good
        allAnswered.phase = .awaitingClaims(
            discard: Tile.tiles("1D")[0], by: .east, responses: [.south: .pass, .west: .pass, .north: .pass]
        )
        #expect(!allAnswered.isWellFormed())
        // Claims for tiles the seat doesn't hold trap when the window resolves.
        for claim: Claim in [.pung, .kang, .win, .chow(.suited(.dots, 2), .suited(.dots, 3))] {
            var impossible = good
            impossible[.south].concealed = Tile.tiles("9B 9B 9B 9C 9C 9C 5B 5B 5B 5C 5C 5C 7B 7B 7C 7C")
            impossible.phase = .awaitingClaims(discard: Tile.tiles("1D")[0], by: .east, responses: [.south: .claim(claim)])
            #expect(!impossible.isWellFormed(), "\(claim)")
            impossible.phase = .awaitingClaims(discard: Tile.tiles("1D")[0], by: .east, responses: [.south: .pass])
            #expect(impossible.isWellFormed())
        }
    }

    @Test("Robbed kang stores the best reading in the outcome")
    func robbedKangPath() throws {
        var state = GameState.newGame(seed: 7, rules: rules)
        let declarer = Seat.east
        let robber = Seat.south
        let tile = Tile.tiles("5D")[0]
        state[declarer].concealed = Tile.tiles("5D 1B 2B 3B 4B 5B 6B 7B 8B 9B 1C 2C 3C 9C")
        state[declarer].melds = [Meld(kind: .pung, tiles: Tile.tiles("5D 5D 5D"), isExposed: true)]
        state[robber].concealed = Tile.tiles("1D 1D 1D 2D 2D 2D 3D 3D 3D 4B 5B 6B 7C 8C 9C 5D")
        state[robber].melds = []
        state[robber].flowerCount = 1
        state.phase = .readyToDiscard(seat: declarer)
        state.turn = declarer

        guard case .applied(var current, _) = Reducer.apply(.declareKang(tile), to: state, rules: rules),
              case .awaitingKangRob = current.phase else {
            Issue.record("promotion did not open the rob window")
            return
        }
        for seat in [Seat.south, .west, .north] {
            let response: ClaimResponse = seat == robber ? .claim(.win) : .pass
            guard case .applied(let next, _) = Reducer.apply(.respond(seat: seat, response), to: current, rules: rules) else {
                Issue.record("rob response rejected for \(seat)")
                return
            }
            current = next
        }
        guard case .finished(.won(let winner, let score, _)) = current.phase else {
            Issue.record("rob did not finish the hand")
            return
        }
        #expect(winner == robber)
        #expect(score.winType == .robbedKang)
        #expect(score.ambitions.contains(.allChow))
    }

    // MARK: - Kang needs a replacement tile

    private func emptyWall(_ state: inout GameState) {
        state.wall = Wall(tiles: [])
    }

    @Test("Concealed kang is neither offered nor accepted on an empty wall")
    func concealedKangEmptyWall() {
        var state = GameState.newGame(seed: 1, rules: rules)
        let seat = state.dealer
        state[seat].concealed = Tile.tiles("5D 5D 5D 5D 1B 2B 3B 4B 5B 6B 7B 8B 9B 1C 1C 1C 7C")
        let kang = Action.declareKang(Tile.tiles("5D")[0])
        #expect(Reducer.legalActions(in: state, for: seat, rules: rules).contains(kang))

        emptyWall(&state)
        #expect(!Reducer.legalActions(in: state, for: seat, rules: rules).contains(kang))
        if case .applied = Reducer.apply(kang, to: state, rules: rules) {
            Issue.record("kang accepted on an empty wall")
        }
    }

    @Test("Upgrade to kang is refused on an empty wall before the rob window opens")
    func promotedKangEmptyWall() {
        var state = GameState.newGame(seed: 1, rules: rules)
        let seat = Seat.east
        state[seat].concealed = Tile.tiles("5D 1B 2B 3B 4B 5B 6B 7B 8B 9B 1C 2C 3C 9C")
        state[seat].melds = [Meld(kind: .pung, tiles: Tile.tiles("5D 5D 5D"), isExposed: true)]
        state.phase = .readyToDiscard(seat: seat)
        state.turn = seat
        let kang = Action.declareKang(Tile.tiles("5D")[0])
        #expect(Reducer.legalActions(in: state, for: seat, rules: rules).contains(kang))

        emptyWall(&state)
        #expect(!Reducer.legalActions(in: state, for: seat, rules: rules).contains(kang))
        if case .applied(let next, _) = Reducer.apply(kang, to: state, rules: rules) {
            Issue.record("upgrade accepted on an empty wall: \(next.phase)")
        }
    }

    @Test("Kang claim on the last discard is not offered; Pung still is")
    func claimedKangEmptyWall() {
        var state = GameState.newGame(seed: 1, rules: rules)
        let discard = Tile.tiles("5D")[0]
        state[.south].concealed = Tile.tiles("5D 5D 5D 1B 2B 3B 4B 5B 6B 7B 8B 9B 1C 2C 3C 9C")
        state.phase = .awaitingClaims(discard: discard, by: .east, responses: [:])
        state.turn = .east
        #expect(Reducer.legalClaims(for: .south, discard: discard, by: .east, state: state, rules: rules).contains(.kang))

        emptyWall(&state)
        let claims = Reducer.legalClaims(for: .south, discard: discard, by: .east, state: state, rules: rules)
        #expect(!claims.contains(.kang))
        #expect(claims.contains(.pung))
        if case .applied = Reducer.apply(.respond(seat: .south, .claim(.kang)), to: state, rules: rules) {
            Issue.record("kang claim accepted on an empty wall")
        }
    }
}
