import Foundation
import Testing
@testable import MahjongAI
@testable import MahjongCore

@Suite("Advice performance — coach latency stays imperceptible")
struct AdvicePerformanceTests {

    @Test("Coach.advise stays fast across many real decision points")
    func adviseLatency() {
        let rules = RuleSet.standard
        let bots: [Seat: BotPlayer] = Dictionary(uniqueKeysWithValues: Seat.allCases.map { ($0, BotPlayer()) })
        var samples: [(seconds: Double, state: GameState, seat: Seat)] = []
        func measure(_ state: GameState, _ seat: Seat) -> Double {
            let start = ContinuousClock.now
            _ = Coach.advise(state: state, seat: seat, rules: rules)
            return (ContinuousClock.now - start) / .seconds(1)
        }

        for seed: UInt64 in 1...5 {
            var state = GameState.newGame(seed: seed, rules: rules)
            var steps = 0
            while steps < 300 {
                steps += 1
                guard let seat = GameRunner.actingSeat(in: state) else { break }

                samples.append((measure(state, seat), state, seat))

                guard let action = bots[seat]?.decide(state: state, seat: seat, rules: rules),
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
        }

        let sorted = samples.map(\.seconds).sorted()
        let avg = sorted.reduce(0, +) / Double(sorted.count)
        let p95 = sorted[Int(Double(sorted.count) * 0.95)]
        let worst = sorted.last ?? 0
        print("Coach.advise over \(samples.count) decisions: avg \(Int(avg * 1000))ms, p95 \(Int(p95 * 1000))ms, worst \(Int(worst * 1000))ms")

        // Generous ceiling: advice must never take long enough to feel like a
        // hang even on hardware slower than CI. One slow sample may only mean
        // the machine was busy (suites run in parallel), so the slowest
        // positions are timed again and the best of three counts.
        for sample in samples.sorted(by: { $0.seconds > $1.seconds }).prefix(10) {
            let best = (0..<3).map { _ in measure(sample.state, sample.seat) }.min() ?? 0
            #expect(min(best, sample.seconds) < 1.5, "seed \(sample.state.seed), \(sample.seat)")
        }
    }
}
