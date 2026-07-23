import Foundation

public enum WinType: String, Codable, Sendable, Hashable {
    /// Self-drawn win from the wall (pays double). A hand dealt already
    /// complete also counts as búnot — simplest interpretation; flagged.
    case bunot
    /// Win off another player's discard.
    case todas
    /// Win by taking the fourth tile as another player promotes an exposed
    /// pung to a kang.
    case robbedKang
}

public struct Score: Codable, Sendable, Equatable, Hashable {
    public var winType: WinType
    public var ambitions: [Ambition]
    public var markers: Int

    public init(winType: WinType, ambitions: [Ambition], markers: Int) {
        self.winType = winType
        self.ambitions = ambitions
        self.markers = markers
    }
}

public enum Outcome: Codable, Sendable, Equatable, Hashable {
    case won(by: Seat, score: Score, decomposition: WinDecomposition)
    /// Wall exhausted with no winner.
    case drawn
}

public enum Claim: Codable, Sendable, Equatable, Hashable {
    case win
    case pung
    case kang
    /// The two concealed tiles that complete the run with the discard.
    case chow(Tile, Tile)
}

public enum ClaimResponse: Codable, Sendable, Equatable, Hashable {
    case pass
    case claim(Claim)
}

public enum GamePhase: Codable, Sendable, Equatable {
    case readyToDraw(seat: Seat)
    case readyToDiscard(seat: Seat)
    /// Claim window after a discard. `responses` accumulates pass/claim from
    /// the three non-discarders; once all three have responded the reducer
    /// resolves by priority (win > pung/kang > chow) and advances. Claim
    /// resolution is deliberately its own phase, never inlined in the turn loop.
    case awaitingClaims(discard: Tile, by: Seat, responses: [Seat: ClaimResponse])
    /// Interrupt window before an exposed pung is promoted. Only Win and Pass
    /// are legal; an all-pass result completes the kang and replacement draw.
    case awaitingKangRob(tile: Tile, by: Seat, responses: [Seat: ClaimResponse])
    case finished(Outcome)
}
