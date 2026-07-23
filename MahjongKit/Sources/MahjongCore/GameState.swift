import Foundation

public struct GameState: Codable, Sendable, Equatable {
    /// Indexed by `Seat.rawValue`.
    public var players: [Player]
    public var wall: Wall
    public var dealer: Seat
    /// Round wind rotates E→S→W→N; a round is four hands. Rotation across
    /// hands is driven by the app (Phase 3), not by the reducer.
    public var roundWind: Seat
    /// Seat currently expected to act (the discarder while claims are open).
    public var turn: Seat
    public var phase: GamePhase
    public var rng: SeededRNG
    /// The seed this hand was created from, kept for replay bookkeeping.
    public var seed: UInt64
    /// True while the acting player's 17th tile came from the wall (or the
    /// opening deal), which makes a declared win búnot; false after a claim,
    /// which makes it tódas. A hand dealt already complete counts as búnot —
    /// simplest interpretation; flagged.
    public var lastTileFromWall: Bool

    public subscript(seat: Seat) -> Player {
        get { players[seat.rawValue] }
        set { players[seat.rawValue] = newValue }
    }

    public init(players: [Player], wall: Wall, dealer: Seat, roundWind: Seat, turn: Seat, phase: GamePhase, rng: SeededRNG, seed: UInt64, lastTileFromWall: Bool = true) {
        precondition(players.count == 4)
        self.players = players
        self.wall = wall
        self.dealer = dealer
        self.roundWind = roundWind
        self.turn = turn
        self.phase = phase
        self.rng = rng
        self.seed = seed
        self.lastTileFromWall = lastTileFromWall
    }

    /// Starts a fresh game: seeded dice roll picks the dealer, then deals the
    /// first hand. (No physical wall-breaking simulation, per brief.)
    public static func newGame(seed: UInt64, rules: RuleSet = .standard) -> GameState {
        var rng = SeededRNG(seed: seed)
        let d1 = Int.random(in: 1...6, using: &rng)
        let d2 = Int.random(in: 1...6, using: &rng)
        let dealer = dealer(forDiceTotal: d1 + d2)
        return dealHand(dealer: dealer, roundWind: .east, rng: rng, seed: seed, rules: rules)
    }

    /// Physical counting starts with East as count 1, so a total of 5 wraps
    /// back to East (rather than treating East as zero).
    static func dealer(forDiceTotal total: Int) -> Seat {
        precondition((2...12).contains(total))
        return Seat(rawValue: (total - 1) % 4)!
    }

    /// Starts a subsequent hand with an explicit dealer and round wind
    /// (dealer retention/rotation is app policy, applied between hands).
    public static func newHand(seed: UInt64, dealer: Seat, roundWind: Seat, rules: RuleSet = .standard) -> GameState {
        dealHand(dealer: dealer, roundWind: roundWind, rng: SeededRNG(seed: seed), seed: seed, rules: rules)
    }

    private static func dealHand(dealer: Seat, roundWind: Seat, rng: SeededRNG, seed: UInt64, rules: RuleSet) -> GameState {
        var rng = rng
        var wall = Wall.standard(using: &rng)
        var players = Seat.allCases.map { Player(seat: $0) }

        // 16 tiles per player, one seat at a time in turn order from the
        // dealer, then the dealer's extra 17th. (Physical 4-at-a-time dealing
        // order doesn't affect outcomes once the wall is shuffled.)
        var seat = dealer
        for _ in 0..<4 {
            for _ in 0..<16 {
                players[seat.rawValue].concealed.append(wall.drawFromHead()!)
            }
            seat = seat.next
        }
        players[dealer.rawValue].concealed.append(wall.drawFromHead()!)

        // Reveal dealt flowers and replace from the tail, dealer first, looping
        // until every hand is flower-free.
        seat = dealer
        for _ in 0..<4 {
            while let bonusIndex = players[seat.rawValue].concealed.firstIndex(where: \.isBonus) {
                players[seat.rawValue].concealed.remove(at: bonusIndex)
                players[seat.rawValue].flowerCount += 1
                if let replacement = wall.drawFromTail() {
                    players[seat.rawValue].concealed.append(replacement)
                }
            }
            seat = seat.next
        }

        // The dealer holds 17 and discards first — no opening draw.
        return GameState(
            players: players,
            wall: wall,
            dealer: dealer,
            roundWind: roundWind,
            turn: dealer,
            phase: .readyToDiscard(seat: dealer),
            rng: rng,
            seed: seed
        )
    }
}
