import Testing
@testable import MahjongAI
@testable import MahjongCore

@Suite("Bot skill — low-skill bots stay legal, deterministic, and fallible")
struct BotSkillTests {

    private let rules = RuleSet.standard

    @Test("Low-skill games complete legally and deterministically")
    func lowSkillGamesTerminate() {
        let controllers: [Seat: any PlayerController] = Dictionary(
            uniqueKeysWithValues: Seat.allCases.map { ($0, BotPlayer(aggressiveness: 0.3, skill: 0.45)) }
        )
        for seed: UInt64 in 1...8 {
            let result = GameRunner.run(seed: seed, controllers: controllers, rules: rules)
            #expect(result.rejections.isEmpty, "seed \(seed): \(result.rejections)")
            guard case .finished = result.finalState.phase else {
                Issue.record("Game did not finish (seed \(seed))")
                continue
            }
            // Same seed, same controllers → identical run.
            let again = GameRunner.run(seed: seed, controllers: controllers, rules: rules)
            #expect(again.actions == result.actions)
        }
    }

    @Test("Full skill is byte-identical to the pre-skill default")
    func fullSkillUnchanged() {
        let explicit: [Seat: any PlayerController] = Dictionary(
            uniqueKeysWithValues: Seat.allCases.map { ($0, BotPlayer(aggressiveness: 0.5, skill: 1.0)) }
        )
        let implicit: [Seat: any PlayerController] = Dictionary(
            uniqueKeysWithValues: Seat.allCases.map { ($0, BotPlayer()) }
        )
        for seed: UInt64 in [3, 11, 27] {
            let a = GameRunner.run(seed: seed, controllers: explicit, rules: rules)
            let b = GameRunner.run(seed: seed, controllers: implicit, rules: rules)
            #expect(a.actions == b.actions)
        }
    }

    @Test("Low skill measurably diverges from full skill")
    func lowSkillDiverges() {
        let sharp = BotPlayer(aggressiveness: 0.5, skill: 1.0)
        let dull = BotPlayer(aggressiveness: 0.5, skill: 0.45)
        var diverged = false

        // Walk sharp-bot games; whenever the dull bot would choose differently
        // at the same state, the fumble mechanism is demonstrably active.
        for seed: UInt64 in 1...6 where !diverged {
            var state = GameState.newGame(seed: seed, rules: rules)
            var steps = 0
            while steps < 400, !diverged {
                steps += 1
                guard let seat = GameRunner.actingSeat(in: state) else { break }
                let a = sharp.decide(state: state, seat: seat, rules: rules)
                let b = dull.decide(state: state, seat: seat, rules: rules)
                if a != b {
                    diverged = true
                    break
                }
                guard let action = a,
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
        }
        #expect(diverged, "skill 0.45 never changed a decision across sampled games")
    }
}
