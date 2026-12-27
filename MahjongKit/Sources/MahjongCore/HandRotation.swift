import Foundation

/// Between-hands policy: who deals next and which round wind applies. It
/// lives in the engine so every surface — solo, multiplayer host, tests —
/// shares one answer instead of re-deriving it (PRD "one rules truth").
///
/// Shipped interpretation (Filipino house rules vary; flagged in the PRD):
/// - The dealer (máno) keeps the deal after winning AND after a drawn hand.
/// - The deal passes to the right (`Seat.next`) when another seat wins.
/// - The round wind advances E→S→W→N every four passes of the deal and wraps
///   back to East after sixteen — a session is open-ended by design.
public enum HandRotation {
    public struct Next: Equatable, Sendable {
        public var dealer: Seat
        public var roundWind: Seat
        /// Cumulative passes of the deal in this session (feeds the wind).
        public var dealPasses: Int

        public init(dealer: Seat, roundWind: Seat, dealPasses: Int) {
            self.dealer = dealer
            self.roundWind = roundWind
            self.dealPasses = dealPasses
        }
    }

    public static func next(after outcome: Outcome, dealer: Seat, dealPasses: Int) -> Next {
        var nextDealer = dealer
        var passes = dealPasses
        if case .won(let winner, _, _) = outcome, winner != dealer {
            nextDealer = dealer.next
            passes += 1
        }
        return Next(dealer: nextDealer, roundWind: roundWind(forDealPasses: passes), dealPasses: passes)
    }

    /// E for passes 0–3, S for 4–7, W for 8–11, N for 12–15, then E again.
    public static func roundWind(forDealPasses passes: Int) -> Seat {
        precondition(passes >= 0)
        return Seat(rawValue: (passes / 4) % 4)!
    }
}
