import Testing
@testable import MahjongAI
@testable import MahjongCore

@Suite("Gate 1 — full bot-vs-bot games from fixed seeds")
struct BotSimulationTests {

    private func controllers(aggressiveness: Double = 0.5) -> [Seat: any PlayerController] {
        var result: [Seat: any PlayerController] = [:]
        for seat in Seat.allCases {
            result[seat] = BotPlayer(aggressiveness: aggressiveness)
        }
        return result
    }

    @Test("50 seeded games terminate legally, score wins, and replay identically")
    func fiftySeededGames() {
        var wins = 0
        var draws = 0

        for seed in 1...50 {
            let seed = UInt64(seed)
            let first = GameRunner.run(seed: seed, controllers: controllers())
            #expect(first.rejections.isEmpty, "seed \(seed): \(first.rejections)")

            switch first.finalState.phase {
            case .finished(.won(let by, let score, let decomposition)):
                wins += 1
                #expect(score.markers >= 1, "seed \(seed): win with no markers")
                #expect(!score.ambitions.isEmpty, "seed \(seed): win with no win-type ambition")
                // The winner really holds a valid 17 + kangCount win.
                let winner = first.finalState[by]
                let kangs = decomposition.sets.count { $0.kind == .kang }
                #expect(winner.tileCount == 17 + kangs, "seed \(seed): winner holds \(winner.tileCount) tiles")
            case .finished(.drawn):
                draws += 1
                // A legal draw only happens with the wall exhausted.
                #expect(first.finalState.wall.isEmpty, "seed \(seed): drawn with tiles left")
            default:
                Issue.record("seed \(seed): game did not finish: \(first.finalState.phase)")
            }

            // Same seed + same bots ⇒ identical action log and final state.
            let second = GameRunner.run(seed: seed, controllers: controllers())
            #expect(first.actions == second.actions, "seed \(seed): action logs diverge")
            #expect(first.finalState == second.finalState, "seed \(seed): final states diverge")
        }

        #expect(wins + draws == 50)
        // Competent bots should convert a healthy share of hands into wins.
        #expect(wins >= 10, "only \(wins)/50 games ended in a win")
    }

    @Test("Bots never fabricate actions outside the engine's legal set")
    func botsPickFromLegalActions() {
        for seed in [UInt64(3), 33, 333] {
            var state = GameState.newGame(seed: seed)
            let bots = controllers()
            var steps = 0
            while steps < 2_000 {
                steps += 1
                if case .finished = state.phase { break }
                guard let seat = GameRunner.actingSeat(in: state),
                      let action = bots[seat]?.decide(state: state, seat: seat, rules: .standard) else {
                    Issue.record("seed \(seed): no action available")
                    break
                }
                let legal = Reducer.legalActions(in: state, for: seat, rules: .standard)
                #expect(legal.contains(action), "seed \(seed): bot chose \(action) not in \(legal)")
                guard case .applied(let next, _) = Reducer.apply(action, to: state, rules: .standard) else {
                    Issue.record("seed \(seed): legal action rejected")
                    break
                }
                state = next
            }
        }
    }

    @Test("Shanten estimator: complete hand is 0, waiting hand is 1")
    func estimatorSanity() {
        let complete = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C")
        #expect(ShantenEstimator.distanceToWin(concealed: complete, melds: []) == 0)

        // Drop one tile: 16 tiles waiting on it.
        let waiting = Array(complete.dropLast())
        #expect(ShantenEstimator.distanceToWin(concealed: waiting, melds: []) == 1)

        // A meld banks a set: 4 concealed sets + pair + exposed pung = complete.
        let meld = Meld(kind: .pung, tiles: Tile.tiles("9C 9C 9C"), isExposed: true)
        let fourteen = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 7C 7C")
        #expect(ShantenEstimator.distanceToWin(concealed: fourteen, melds: [meld]) == 0)

        // A fresh random-ish hand is far from winning.
        let scattered = Tile.tiles("1D 4D 7D 2B 5B 8B 3C 6C 9C 1B 9B 1C 9D 2D 5C 8C")
        #expect(ShantenEstimator.distanceToWin(concealed: scattered, melds: []) > 3)
    }
}
