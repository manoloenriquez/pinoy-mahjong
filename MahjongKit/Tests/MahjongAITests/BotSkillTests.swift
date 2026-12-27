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
        #expect(
            firstDivergence(between: sharp, and: dull, seeds: 1...6) != nil,
            "skill 0.45 never changed a decision across sampled games"
        )
    }

    // MARK: - Hard (the menu's third preset: aggressiveness 0.85, full skill)

    @Test("Hard bots complete games legally and deterministically")
    func hardGamesTerminate() {
        let controllers: [Seat: any PlayerController] = Dictionary(
            uniqueKeysWithValues: Seat.allCases.map { ($0, BotPlayer(aggressiveness: 0.85, skill: 1.0)) }
        )
        for seed: UInt64 in 1...8 {
            let result = GameRunner.run(seed: seed, controllers: controllers, rules: rules)
            #expect(result.rejections.isEmpty, "seed \(seed): \(result.rejections)")
            guard case .finished = result.finalState.phase else {
                Issue.record("Hard game did not finish (seed \(seed))")
                continue
            }
            let again = GameRunner.run(seed: seed, controllers: controllers, rules: rules)
            #expect(again.actions == result.actions)
            #expect(again.finalState == result.finalState)
        }
    }

    @Test("Hard aggressiveness measurably diverges from Normal")
    func hardDiverges() {
        let normal = BotPlayer(aggressiveness: 0.5, skill: 1.0)
        let hard = BotPlayer(aggressiveness: 0.85, skill: 1.0)
        let divergence = firstDivergence(between: normal, and: hard, seeds: 1...12)
        #expect(divergence != nil, "aggressiveness 0.85 never changed a decision across sampled games")
        if let divergence {
            // Both picks must still be legal — Hard is a different choice,
            // never a rule-bending one.
            let legal = Reducer.legalActions(in: divergence.state, for: divergence.seat, rules: rules)
            #expect(legal.contains(divergence.a))
            #expect(legal.contains(divergence.b))
        }
    }

    // MARK: - Helpers

    /// Walks games played by `a`; returns the first state where `b` would
    /// choose differently (proof that the tuning knob is live), or nil.
    private func firstDivergence(
        between a: BotPlayer,
        and b: BotPlayer,
        seeds: ClosedRange<UInt64>
    ) -> (state: GameState, seat: Seat, a: Action, b: Action)? {
        for seed in seeds {
            var state = GameState.newGame(seed: seed, rules: rules)
            var steps = 0
            while steps < 600 {
                steps += 1
                guard let seat = GameRunner.actingSeat(in: state) else { break }
                let pickA = a.decide(state: state, seat: seat, rules: rules)
                let pickB = b.decide(state: state, seat: seat, rules: rules)
                if let pickA, let pickB, pickA != pickB {
                    return (state, seat, pickA, pickB)
                }
                guard let action = pickA,
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
        }
        return nil
    }
}
