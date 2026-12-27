import Foundation
import Testing
@testable import MahjongAI
@testable import MahjongCore

/// Mirrors the app's `Difficulty.makeBot()` presets (the app type is not
/// visible to the package). Keep in sync with PinoyMahjong/ViewModel/GameOptions.swift.
enum Preset: String, CaseIterable {
    case easy, normal, hard

    var bot: BotPlayer {
        switch self {
        case .easy: BotPlayer(aggressiveness: 0.3, skill: 0.45, tracksVisibleTiles: false, defends: false)
        case .normal: BotPlayer(aggressiveness: 0.5, skill: 0.8, tracksVisibleTiles: true, defends: false)
        case .hard: BotPlayer(aggressiveness: 0.85, skill: 1.0, tracksVisibleTiles: true, defends: true)
        }
    }
}

@Suite("Difficulty — fair, distinct, and stronger where it should be")
struct DifficultyTests {

    private let rules = RuleSet.standard

    // MARK: - Fairness: bots never read hidden information

    /// Replaces everything this seat cannot see — other hands, other seats'
    /// concealed kangs, the wall — with different tiles. Counts are kept so
    /// public facts (hand sizes, wall count, meld counts) are unchanged.
    private func scrambleHidden(_ state: GameState, keeping seat: Seat, salt: UInt64) -> GameState {
        var rng = SeededRNG(seed: salt)
        var state = state
        func randomTile() -> Tile {
            .suited(Suit.allCases[Int.random(in: 0..<3, using: &rng)], Int.random(in: 1...9, using: &rng))
        }
        for other in Seat.allCases where other != seat {
            state[other].concealed = state[other].concealed.map { _ in randomTile() }
            state[other].melds = state[other].melds.map { meld in
                guard meld.kind == .kang, !meld.isExposed else { return meld }
                return Meld(kind: .kang, tiles: Array(repeating: randomTile(), count: 4), isExposed: false)
            }
        }
        state.wall = Wall(tiles: state.wall.tiles.map { _ in randomTile() })
        state.rng = SeededRNG(seed: salt &* 31)
        return state
    }

    @Test("Bot and coach decisions ignore hidden hands, hidden kangs and the wall")
    func decisionsUseOnlyPublicInformation() {
        let deciders: [(String, BotPlayer)] = Preset.allCases.map { ($0.rawValue, $0.bot) }
        var checked = 0
        for seed: UInt64 in 1...6 {
            var state = GameState.newGame(seed: seed, rules: rules)
            var steps = 0
            while steps < 400 {
                steps += 1
                guard let seat = GameRunner.actingSeat(in: state) else { break }
                if case .readyToDraw = state.phase {
                    // A draw reads the wall by design (it is the engine's move,
                    // not a decision); skip.
                } else {
                    let scrambled = scrambleHidden(state, keeping: seat, salt: seed &* 1000 &+ UInt64(steps))
                    for (name, bot) in deciders {
                        let original = bot.decide(state: state, seat: seat, rules: rules)
                        let blind = bot.decide(state: scrambled, seat: seat, rules: rules)
                        #expect(original == blind, "\(name) bot changed its decision when hidden data changed (seed \(seed), step \(steps))")
                    }
                    let advice = Coach.advise(state: state, seat: seat, rules: rules)
                    let blindAdvice = Coach.advise(state: scrambled, seat: seat, rules: rules)
                    #expect(advice == blindAdvice, "coach advice changed with hidden data (seed \(seed), step \(steps))")
                    checked += 1
                }
                guard let action = Preset.hard.bot.decide(state: state, seat: seat, rules: rules),
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
        }
        #expect(checked > 100)
    }

    @Test("Visible tiles exclude other seats' concealed kangs but include your own")
    func visibleTilesRespectConcealedKangs() {
        var state = GameState.newGame(seed: 2, rules: rules)
        let kang = Meld(kind: .kang, tiles: Tile.tiles("5D 5D 5D 5D"), isExposed: false)
        state[.south].melds = [kang]
        let five = Tile.tiles("5D")[0]
        let fromEast = VisibleTiles(state: state, seat: .east)
        let fromSouth = VisibleTiles(state: state, seat: .south)
        #expect(fromSouth.seen(five) >= 4)
        // East sees only what is face-up; South's kang is four backs.
        #expect(fromEast.seen(five) == state[.east].concealed.count { $0 == five })
    }

    // MARK: - Distinct behavior

    private func firstDivergence(_ a: BotPlayer, _ b: BotPlayer, seeds: ClosedRange<UInt64>) -> Bool {
        for seed in seeds {
            var state = GameState.newGame(seed: seed, rules: rules)
            for _ in 0..<600 {
                guard let seat = GameRunner.actingSeat(in: state) else { break }
                let pickA = a.decide(state: state, seat: seat, rules: rules)
                let pickB = b.decide(state: state, seat: seat, rules: rules)
                if pickA != pickB { return true }
                guard let action = pickA,
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
        }
        return false
    }

    @Test("Each difficulty makes decisions the others would not")
    func levelsDiverge() {
        #expect(firstDivergence(Preset.easy.bot, Preset.normal.bot, seeds: 1...6))
        #expect(firstDivergence(Preset.normal.bot, Preset.hard.bot, seeds: 1...6))
        // Normal's efficiency is live on its own, not just via aggressiveness.
        let baseline = BotPlayer(aggressiveness: 0.5, skill: 1.0)
        #expect(firstDivergence(baseline, Preset.normal.bot, seeds: 1...6))
    }

    /// Plays `games` hands with `strong` in two opposite seats and `weak` in
    /// the other two, then again with the seats swapped (removing seat bias).
    private func headToHead(strong: BotPlayer, weak: BotPlayer, seeds: ClosedRange<UInt64>) -> (strong: Int, weak: Int) {
        var strongWins = 0
        var weakWins = 0
        for swap in [false, true] {
            var controllers: [Seat: any PlayerController] = [:]
            for seat in Seat.allCases {
                let strongSeat = (seat.rawValue % 2 == 0) != swap
                controllers[seat] = strongSeat ? strong : weak
            }
            for seed in seeds {
                let result = GameRunner.run(seed: seed, controllers: controllers, rules: rules)
                #expect(result.rejections.isEmpty, "seed \(seed): \(result.rejections)")
                if case .finished(.won(let winner, _, _)) = result.finalState.phase {
                    let strongSeat = (winner.rawValue % 2 == 0) != swap
                    if strongSeat { strongWins += 1 } else { weakWins += 1 }
                }
            }
        }
        return (strongWins, weakWins)
    }

    @Test("Hard out-wins Easy at a mixed table")
    func hardBeatsEasy() {
        let result = headToHead(strong: Preset.hard.bot, weak: Preset.easy.bot, seeds: 1...20)
        #expect(result.strong > result.weak, "Hard \(result.strong) vs Easy \(result.weak)")
    }

    // MARK: - Long simulation (opt-in)

    /// `MAHJONG_LONG_SIM=1000 swift test -c release --filter longSimulation`
    /// plays that many hands per difficulty plus mixed tables, checking every
    /// hand ends legally. Skipped in normal runs (it takes minutes in debug).
    @Test("Long simulation across every difficulty (opt-in)")
    func longSimulation() {
        guard let raw = ProcessInfo.processInfo.environment["MAHJONG_LONG_SIM"], let games = Int(raw), games > 0 else {
            return
        }
        for preset in Preset.allCases {
            let controllers = Dictionary(uniqueKeysWithValues: Seat.allCases.map { ($0, preset.bot as any PlayerController) })
            var wins = 0
            var draws = 0
            var markers = 0
            for seed in 1...games {
                let result = GameRunner.run(seed: UInt64(seed) &* 7919, controllers: controllers, rules: rules)
                #expect(result.rejections.isEmpty, "\(preset) seed \(seed): \(result.rejections)")
                switch result.finalState.phase {
                case .finished(.won(_, let score, _)):
                    wins += 1
                    markers += score.markers
                case .finished(.drawn):
                    draws += 1
                default:
                    Issue.record("\(preset) seed \(seed) did not finish")
                }
            }
            print("LONG_SIM \(preset): \(games) hands, \(wins) wins, \(draws) draws, avg markers \(wins > 0 ? Double(markers) / Double(wins) : 0)")
        }
        let seeds = UInt64(1)...UInt64(max(1, games / 2))
        let hardEasy = headToHead(strong: Preset.hard.bot, weak: Preset.easy.bot, seeds: seeds)
        let normalEasy = headToHead(strong: Preset.normal.bot, weak: Preset.easy.bot, seeds: seeds)
        let hardNormal = headToHead(strong: Preset.hard.bot, weak: Preset.normal.bot, seeds: seeds)
        print("LONG_SIM mixed: hard \(hardEasy.strong) vs easy \(hardEasy.weak); normal \(normalEasy.strong) vs easy \(normalEasy.weak); hard \(hardNormal.strong) vs normal \(hardNormal.weak)")
        #expect(hardEasy.strong > hardEasy.weak)
        #expect(normalEasy.strong > normalEasy.weak)
        #expect(hardNormal.strong > hardNormal.weak)
    }
}
