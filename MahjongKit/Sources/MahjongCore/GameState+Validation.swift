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
    public func isWellFormed(rules: RuleSet = .standard) -> Bool {
        guard players.map(\.seat) == Seat.allCases else { return false }
        for player in players {
            guard (0...36).contains(player.flowerCount), player.melds.count <= 5,
                  player.concealed.allSatisfy(\.isWellFormed),
                  player.discards.allSatisfy(\.isWellFormed),
                  player.melds.allSatisfy(\.isWellFormed) else { return false }
        }
        guard wall.tiles.allSatisfy(\.isWellFormed) else { return false }
        switch phase {
        case .readyToDraw, .readyToDiscard, .finished(.drawn):
            return true
        case .awaitingClaims(let tile, let by, let responses):
            return tile.isWellFormed && responses.count < 3
                && responsesAreLegal(responses, reopened: .awaitingClaims(discard: tile, by: by, responses: [:]), rules: rules)
        case .awaitingKangRob(let tile, let by, let responses):
            let declarer = self[by]
            return tile.isWellFormed && responses.count < 3
                && declarer.concealed.contains(tile)
                && declarer.melds.contains { $0.kind == .pung && $0.tiles.first == tile }
                && responsesAreLegal(responses, reopened: .awaitingKangRob(tile: tile, by: by, responses: [:]), rules: rules)
        case .finished(.won(_, _, let decomposition)):
            return decomposition.pair.count == 2 && decomposition.pair.allSatisfy(\.isWellFormed)
                && decomposition.sets.count == 5 && decomposition.sets.allSatisfy(\.isWellFormed)
        }
    }

    /// Stored claims resolve without being vetted again, so a claim for tiles
    /// the seat doesn't hold would trap. Each must be legal in the window as
    /// it first opened.
    private func responsesAreLegal(_ responses: [Seat: ClaimResponse], reopened: GamePhase, rules: RuleSet) -> Bool {
        var open = self
        open.phase = reopened
        return responses.allSatisfy { seat, response in
            Reducer.legalActions(in: open, for: seat, rules: rules).contains(.respond(seat: seat, response))
        }
    }
}

extension Meld {
    var isWellFormed: Bool {
        tiles.count == (kind == .kang ? 4 : 3) && tiles.allSatisfy(\.isWellFormed)
    }
}
