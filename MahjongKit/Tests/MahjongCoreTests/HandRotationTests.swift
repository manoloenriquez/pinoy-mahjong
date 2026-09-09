import Testing
@testable import MahjongCore

@Suite("Hand rotation — dealer retention and round wind (FR-GAME-10/11)")
struct HandRotationTests {

    private func win(by seat: Seat) -> Outcome {
        .won(
            by: seat,
            score: Score(winType: .todas, ambitions: [.todas], markers: 1),
            decomposition: WinDecomposition(pair: [], sets: [])
        )
    }

    @Test("The dealer keeps the deal after winning")
    func dealerWinKeepsDeal() {
        let next = HandRotation.next(after: win(by: .south), dealer: .south, dealPasses: 3)
        #expect(next == HandRotation.Next(dealer: .south, roundWind: .east, dealPasses: 3))
    }

    @Test("The dealer keeps the deal after a drawn hand")
    func drawKeepsDeal() {
        let next = HandRotation.next(after: .drawn, dealer: .west, dealPasses: 5)
        #expect(next == HandRotation.Next(dealer: .west, roundWind: .south, dealPasses: 5))
    }

    @Test("Another seat's win passes the deal to the right")
    func otherWinPassesRight() {
        let next = HandRotation.next(after: win(by: .north), dealer: .east, dealPasses: 0)
        #expect(next.dealer == .south)
        #expect(next.dealPasses == 1)
        #expect(next.roundWind == .east)
        // North's deal passes back around to East.
        let wrap = HandRotation.next(after: win(by: .east), dealer: .north, dealPasses: 3)
        #expect(wrap.dealer == .east)
        #expect(wrap.dealPasses == 4)
        #expect(wrap.roundWind == .south)
    }

    @Test("Round wind advances E→S→W→N every four passes and wraps", arguments: [
        (0, Seat.east), (3, .east), (4, .south), (7, .south), (8, .west),
        (12, .north), (15, .north), (16, .east), (20, .south),
    ])
    func roundWind(passes: Int, expected: Seat) {
        #expect(HandRotation.roundWind(forDealPasses: passes) == expected)
    }
}
