/// Structural checks for state that arrives from outside the engine (a save
/// file). Synthesized decoding accepts shapes the engine and the UI index
/// into blindly, such as three players or a rank of 10, and those would trap.
extension Tile {
    public var isWellFormed: Bool {
        switch self {
        case .suited(_, let rank): (1...9).contains(rank)
        case .bonus(let index): (0..<36).contains(index)
        }
    }
}

extension GameState {
    public var isWellFormed: Bool {
        guard players.map(\.seat) == Seat.allCases else { return false }
        for player in players {
            guard player.flowerCount >= 0, player.melds.count <= 5,
                  player.concealed.allSatisfy(\.isWellFormed),
                  player.discards.allSatisfy(\.isWellFormed),
                  player.melds.allSatisfy(\.isWellFormed) else { return false }
        }
        guard wall.tiles.allSatisfy(\.isWellFormed) else { return false }
        switch phase {
        case .readyToDraw, .readyToDiscard, .finished(.drawn):
            return true
        case .awaitingClaims(let tile, let by, let responses), .awaitingKangRob(let tile, let by, let responses):
            return tile.isWellFormed && responses[by] == nil && responses.count < 3
        case .finished(.won(_, _, let decomposition)):
            return decomposition.pair.count == 2 && decomposition.pair.allSatisfy(\.isWellFormed)
                && decomposition.sets.count == 5 && decomposition.sets.allSatisfy(\.isWellFormed)
        }
    }
}

extension Meld {
    var isWellFormed: Bool {
        tiles.count == (kind == .kang ? 4 : 3) && tiles.allSatisfy(\.isWellFormed)
    }
}
