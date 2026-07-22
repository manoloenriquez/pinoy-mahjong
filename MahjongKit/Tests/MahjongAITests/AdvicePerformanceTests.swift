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
        var samples: [Double] = []

        for seed: UInt64 in 1...5 {
            var state = GameState.newGame(seed: seed, rules: rules)
            var steps = 0
            while steps < 300 {
                steps += 1
                guard let seat = GameRunner.actingSeat(in: state) else { break }

                let start = ContinuousClock.now
                _ = Coach.advise(state: state, seat: seat, rules: rules)
                let elapsed = ContinuousClock.now - start
                samples.append(Double(elapsed.components.attoseconds) / 1e18 + Double(elapsed.components.seconds))

                guard let action = bots[seat]?.decide(state: state, seat: seat, rules: rules),
                      case .applied(let next, _) = Reducer.apply(action, to: state, rules: rules) else { break }
                state = next
            }
        }

        let sorted = samples.sorted()
        let avg = samples.reduce(0, +) / Double(samples.count)
        let p95 = sorted[Int(Double(sorted.count) * 0.95)]
        let worst = sorted.last ?? 0
        print("Coach.advise over \(samples.count) decisions: avg \(Int(avg * 1000))ms, p95 \(Int(p95 * 1000))ms, worst \(Int(worst * 1000))ms")

        // Generous ceiling: advice must never take long enough to feel like a
        // hang even on hardware slower than CI.
        #expect(worst < 1.5)
    }
}
