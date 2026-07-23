import Foundation

public enum Action: Codable, Sendable, Equatable, Hashable {
    /// Current seat draws from the wall head.
    case draw
    /// Current seat discards a concealed tile, opening the claim window.
    case discard(Tile)
    /// Current seat declares a self-drawn win (búnot) with a complete hand.
    case declareWin
    /// Current seat declares a kang: either four identical concealed copies,
    /// or the drawn fourth tile of that player's own exposed pung.
    case declareKang(Tile)
    /// A non-actor's pass/claim during a discard or added-kang window.
    case respond(seat: Seat, ClaimResponse)
}
