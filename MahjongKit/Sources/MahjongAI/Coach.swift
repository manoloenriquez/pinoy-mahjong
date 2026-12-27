import Foundation
import MahjongCore

/// A recommended move plus the structured facts behind it. The app layer owns
/// the wording — the coach reports *what* and *why* as data so every surface
/// phrases it through one vocabulary source.
public struct CoachAdvice: Sendable, Equatable {
    public enum Move: Sendable, Equatable {
        case discard(Tile)
        case declareWin
        case declareKang(Tile)
        case claim(Claim)
        case pass
    }

    public enum Rationale: Sendable, Equatable {
        /// The hand is complete right now.
        case winningHand
        /// Distance-to-win after making the move (0 = waiting on nothing).
        case keepsBestDistance(Int)
        /// No same-suit tile within two ranks — nothing connects to it.
        case isolatedTile
        /// Rank 1/9: fewer runs can use it.
        case terminalTile
        /// The claim finishes this kind of set.
        case completesSet(MeldKind)
        /// Passing is right: taking the claim wouldn't get closer than this.
        case claimDoesNotHelp(Int)
        /// A kang banks a whole set and draws a replacement tile.
        case kangBanksSet
        /// After the move the hand is one tile from winning: these tiles
        /// complete it, and this many copies are still unseen (in the wall or
        /// other hands) from this player's point of view.
        case waitingOn([Tile], unseen: Int)
        /// The hand has a winning shape, but every copy of the tiles that
        /// would complete it is already visible to this player.
        case deadWait([Tile])
        /// Of the equally close discards, this one keeps the most unseen
        /// tiles that would improve the hand (tile efficiency).
        case keepsMostChances(Int)
    }

    public var move: Move
    /// Primary reason first.
    public var rationale: [Rationale]

    public init(move: Move, rationale: [Rationale]) {
        self.move = move
        self.rationale = rationale
    }

    /// The engine action this advice corresponds to for `seat`.
    public func action(for seat: Seat) -> Action {
        switch move {
        case .discard(let tile): .discard(tile)
        case .declareWin: .declareWin
        case .declareKang(let tile): .declareKang(tile)
        case .claim(let claim): .respond(seat: seat, .claim(claim))
        case .pass: .respond(seat: seat, .pass)
        }
    }
}

/// Heuristic move advisor for the beginner coach. Pure function of
/// (GameState, seat, RuleSet); shares BotPlayer's scoring spirit (distance-to-
/// win first, isolation and terminal tie-breaks) but additionally reports the
/// facts it used, and never takes speculative break-even claims. All legality
/// comes from the engine.
public enum Coach {
    /// Best move + why for `seat` right now; nil when there is no decision to
    /// make (draws are automatic, and other seats' turns aren't ours).
    public static func advise(state: GameState, seat: Seat, rules: RuleSet) -> CoachAdvice? {
        let actions = Reducer.legalActions(in: state, for: seat, rules: rules)
        guard !actions.isEmpty else { return nil }

        switch state.phase {
        case .readyToDiscard:
            return turnAdvice(from: actions, state: state, seat: seat, rules: rules)
        case .awaitingClaims, .awaitingKangRob:
            return claimAdvice(from: actions, state: state, seat: seat)
        case .readyToDraw, .finished:
            return nil
        }
    }

    // MARK: - Own turn

    private static func turnAdvice(from actions: [Action], state: GameState, seat: Seat, rules: RuleSet) -> CoachAdvice? {
        if actions.contains(.declareWin) {
            return CoachAdvice(move: .declareWin, rationale: [.winningHand])
        }
        let player = state[seat]
        let discards = actions.compactMap { action -> Tile? in
            if case .discard(let tile) = action { tile } else { nil }
        }
        guard !discards.isEmpty else { return nil }

        let bestNow = discards
            .map { distanceAfterDiscarding($0, from: player.concealed, melds: player.melds) }
            .min() ?? .max

        // A kang that doesn't hurt banks a set and draws a fresh tile.
        for action in actions {
            if case .declareKang(let tile) = action {
                var withoutKang = player.concealed
                withoutKang.removeAll { $0 == tile }
                var kangMelds = player.melds
                if let pungIndex = kangMelds.firstIndex(where: { $0.kind == .pung && $0.tiles.first == tile }) {
                    kangMelds[pungIndex] = Meld(
                        kind: .kang,
                        tiles: Array(repeating: tile, count: 4),
                        isExposed: kangMelds[pungIndex].isExposed
                    )
                } else {
                    kangMelds.append(Meld(
                        kind: .kang,
                        tiles: Array(repeating: tile, count: 4),
                        isExposed: false
                    ))
                }
                let after = ShantenEstimator.distanceToWin(concealed: withoutKang, melds: kangMelds)
                if after <= bestNow {
                    return CoachAdvice(move: .declareKang(tile), rationale: [.kangBanksSet, .keepsBestDistance(after)])
                }
            }
        }

        // Baseline ranking, then — like a Normal bot — the most flexible of
        // the equally close discards. Public information only (VisibleTiles).
        let ranked = discards.sorted { discardScore($0, player: player) < discardScore($1, player: player) }
        let visible = VisibleTiles(state: state, seat: seat)
        let closest = ranked.filter { distanceAfterDiscarding($0, from: player.concealed, melds: player.melds) == bestNow }
        func remainder(after tile: Tile) -> [Tile] {
            var rest = player.concealed
            if let index = rest.firstIndex(of: tile) { rest.remove(at: index) }
            return rest
        }
        var acceptance: [Tile: Int] = [:]
        if closest.count > 1 {
            for tile in closest {
                acceptance[tile] = HandAnalysis.liveAcceptance(concealed: remainder(after: tile), melds: player.melds, visible: visible)
            }
        }
        let choice = closest.enumerated().max { lhs, rhs in
            let a = acceptance[lhs.element] ?? 0
            let b = acceptance[rhs.element] ?? 0
            // max() keeps the LAST of equals, so invert the offset order.
            return a != b ? a < b : lhs.offset > rhs.offset
        }?.element ?? ranked.first
        guard let choice else { return nil }

        var rationale: [Rationale] = []
        if case .suited(_, let rank) = choice {
            if neighborCount(of: choice, in: player.concealed) == 0 {
                rationale.append(.isolatedTile)
            }
            if rank == 1 || rank == 9 {
                rationale.append(.terminalTile)
            }
        }
        let after = remainder(after: choice)
        let waits = HandAnalysis.winningTiles(concealed: after, melds: player.melds, rules: rules)
        let liveWaits = waits.filter { visible.unseen($0) > 0 }
        if !liveWaits.isEmpty {
            // Visible counts come from the current state, where the chosen
            // tile is still in hand — it stays counted once it hits the river.
            rationale.append(.waitingOn(liveWaits, unseen: liveWaits.reduce(0) { $0 + visible.unseen($1) }))
        } else if !waits.isEmpty {
            rationale.append(.deadWait(waits))
        } else {
            if let chances = acceptance[choice], Set(acceptance.values).count > 1 {
                rationale.append(.keepsMostChances(chances))
            }
            rationale.append(.keepsBestDistance(distanceAfterDiscarding(choice, from: player.concealed, melds: player.melds)))
        }
        return CoachAdvice(move: .discard(choice), rationale: rationale)
    }

    private typealias Rationale = CoachAdvice.Rationale

    /// Same ranking spirit as BotPlayer at neutral aggressiveness; lower =
    /// better to throw away.
    private static func discardScore(_ tile: Tile, player: Player) -> Int {
        let distance = distanceAfterDiscarding(tile, from: player.concealed, melds: player.melds)
        var score = distance * 10_000

        if case .suited(let suit, let rank) = tile {
            score += neighborCount(of: tile, in: player.concealed) * 100
            if rank == 1 || rank == 9 {
                score -= 100
            }
            score += suit.order * 10 + rank
        }
        return score
    }

    private static func neighborCount(of tile: Tile, in concealed: [Tile]) -> Int {
        guard case .suited(let suit, let rank) = tile else { return 0 }
        var neighbors = 0
        var seenSelf = false
        for other in concealed {
            if other == tile, !seenSelf {
                seenSelf = true
                continue
            }
            if case .suited(let s, let r) = other, s == suit, abs(r - rank) <= 2 {
                neighbors += 1
            }
        }
        return neighbors
    }

    private static func distanceAfterDiscarding(_ tile: Tile, from concealed: [Tile], melds: [Meld]) -> Int {
        var rest = concealed
        if let index = rest.firstIndex(of: tile) {
            rest.remove(at: index)
        }
        return ShantenEstimator.distanceToWin(concealed: rest, melds: melds)
    }

    // MARK: - Claim window

    private static func claimAdvice(from actions: [Action], state: GameState, seat: Seat) -> CoachAdvice? {
        let discard: Tile
        switch state.phase {
        case .awaitingClaims(let tile, _, _), .awaitingKangRob(let tile, _, _): discard = tile
        default: return nil
        }
        let claims = actions.compactMap { action -> Claim? in
            if case .respond(_, .claim(let claim)) = action { claim } else { nil }
        }
        if claims.contains(.win) {
            return CoachAdvice(move: .claim(.win), rationale: [.winningHand])
        }

        let player = state[seat]
        let currentDistance = ShantenEstimator.distanceToWin(concealed: player.concealed, melds: player.melds)

        if case .awaitingKangRob = state.phase {
            // Win-or-pass window and the win case returned above — pass, with
            // the real distance so the wording stays honest.
            return CoachAdvice(move: .pass, rationale: [.claimDoesNotHelp(currentDistance)])
        }

        let ordered = claims.sorted { claimRank($0) < claimRank($1) }
        for claim in ordered {
            let after = distanceAfterClaim(claim, discard: discard, player: player)
            if after < currentDistance {
                return CoachAdvice(
                    move: .claim(claim),
                    rationale: [.completesSet(meldKind(of: claim)), .keepsBestDistance(after)]
                )
            }
        }
        return CoachAdvice(move: .pass, rationale: [.claimDoesNotHelp(currentDistance)])
    }

    private static func claimRank(_ claim: Claim) -> Int {
        switch claim {
        case .win: -1
        case .kang: 0
        case .pung: 1
        case .chow: 2
        }
    }

    private static func meldKind(of claim: Claim) -> MeldKind {
        switch claim {
        case .kang: .kang
        case .chow: .chow
        case .win, .pung: .pung
        }
    }

    /// Best distance after taking the claim and then making the best discard.
    private static func distanceAfterClaim(_ claim: Claim, discard: Tile, player: Player) -> Int {
        var concealed = player.concealed
        var melds = player.melds

        switch claim {
        case .win:
            return 0
        case .kang:
            concealed.removeAll { $0 == discard }
            melds.append(Meld(kind: .kang, tiles: Array(repeating: discard, count: 4), isExposed: true))
            return ShantenEstimator.distanceToWin(concealed: concealed, melds: melds)
        case .pung:
            concealed.removeFirstOccurrences(of: repeatElement(discard, count: 2))
            melds.append(Meld(kind: .pung, tiles: Array(repeating: discard, count: 3), isExposed: true))
        case .chow(let a, let b):
            concealed.removeFirstOccurrences(of: [a, b])
            melds.append(Meld(kind: .chow, tiles: [a, b, discard], isExposed: true))
        }

        var best = Int.max
        var seen = Set<Tile>()
        for tile in concealed.sorted() where seen.insert(tile).inserted {
            best = min(best, distanceAfterDiscarding(tile, from: concealed, melds: melds))
        }
        return best == .max ? ShantenEstimator.distanceToWin(concealed: concealed, melds: melds) : best
    }
}
