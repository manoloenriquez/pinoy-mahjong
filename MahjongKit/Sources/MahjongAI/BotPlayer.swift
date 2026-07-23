import Foundation
import MahjongCore

/// A seat controller: given a state, produce this seat's next action, or nil
/// when the seat has nothing to do.
public protocol PlayerController: Sendable {
    func decide(state: GameState, seat: Seat, rules: RuleSet) -> Action?
}

/// Heuristic bot. Pure function of (GameState, seat, RuleSet): it enumerates
/// legal actions through the engine and never re-derives rules itself.
public struct BotPlayer: PlayerController, Sendable {
    /// 0...1. Nudges claim willingness and terminal-discard bias; 0.5 is the
    /// v1 default for all bots. Below the 0.75 threshold, claims require a
    /// strict distance-to-win improvement.
    public var aggressiveness: Double

    /// 0...1. At 1 (default) the bot always plays its best-ranked move —
    /// byte-identical to the pre-skill behavior. Below 1 it sometimes plays
    /// the second-best discard and misses marginal claims. The "roll" is a
    /// pure hash of the decision context, so `decide` stays a pure function
    /// and seeded games remain deterministic.
    public var skill: Double

    public init(aggressiveness: Double = 0.5, skill: Double = 1.0) {
        self.aggressiveness = min(max(aggressiveness, 0), 1)
        self.skill = min(max(skill, 0), 1)
    }

    /// Deterministic pseudo-roll: true when this decision should fumble.
    /// Varies turn to turn (the wall count changes on every draw) without any
    /// RNG state.
    private func fumbles(state: GameState, seat: Seat) -> Bool {
        guard skill < 1 else { return false }
        var h = UInt64(state.wall.count &+ 1) &* 0x9E37_79B9_7F4A_7C15
        h ^= UInt64(seat.rawValue &+ 1) &* 0xBF58_476D_1CE4_E5B9
        h ^= UInt64(state[seat].concealed.count &+ 1) &* 0x94D0_49BB_1331_11EB
        h = (h ^ (h >> 31)) &* 0x9E37_79B9_7F4A_7C15
        let roll = Double((h >> 16) % 1000) / 1000
        return roll >= skill
    }

    public func decide(state: GameState, seat: Seat, rules: RuleSet) -> Action? {
        let actions = Reducer.legalActions(in: state, for: seat, rules: rules)
        guard !actions.isEmpty else { return nil }

        switch state.phase {
        case .readyToDraw:
            return .draw
        case .readyToDiscard:
            return turnAction(from: actions, state: state, seat: seat, rules: rules)
        case .awaitingClaims, .awaitingKangRob:
            return claimAction(from: actions, state: state, seat: seat, rules: rules)
        case .finished:
            return nil
        }
    }

    // MARK: - Own turn

    private func turnAction(from actions: [Action], state: GameState, seat: Seat, rules: RuleSet) -> Action {
        if actions.contains(.declareWin) {
            return .declareWin
        }
        let player = state[seat]
        let discards = actions.compactMap { action -> Tile? in
            if case .discard(let tile) = action { tile } else { nil }
        }
        let bestNow = discards
            .map { distanceAfterDiscarding($0, from: player.concealed, melds: player.melds) }
            .min() ?? .max

        // Declare a kang when it doesn't hurt: it banks a set and draws a tile.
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
                if ShantenEstimator.distanceToWin(concealed: withoutKang, melds: kangMelds) <= bestNow {
                    return action
                }
            }
        }

        let ranked = discards.sorted { lhs, rhs in
            discardScore(lhs, player: player) < discardScore(rhs, player: player)
        }
        // A low-skill bot sometimes plays its second-best discard.
        let choice = (fumbles(state: state, seat: seat) && ranked.count > 1) ? ranked[1] : ranked.first
        return .discard(choice ?? player.concealed.sorted().first!)
    }

    /// Lower = better to throw away. Primary: distance-to-win after the
    /// discard. Tie-breaks: prefer shedding isolated tiles and terminals
    /// (1s/9s) over connected middle tiles; final tie-break on tile order for
    /// determinism.
    private func discardScore(_ tile: Tile, player: Player) -> Int {
        let distance = distanceAfterDiscarding(tile, from: player.concealed, melds: player.melds)
        var score = distance * 10_000

        if case .suited(let suit, let rank) = tile {
            var neighbors = 0
            var seenSelf = false
            for other in player.concealed {
                if other == tile, !seenSelf {
                    seenSelf = true
                    continue
                }
                if case .suited(let s, let r) = other, s == suit, abs(r - rank) <= 2 {
                    neighbors += 1
                }
            }
            score += neighbors * 100

            if rank == 1 || rank == 9 {
                // Terminals connect to fewer runs; aggressiveness leans harder
                // into shedding them early.
                score -= 50 + Int(aggressiveness * 100)
            }
            score += suit.order * 10 + rank
        }
        return score
    }

    private func distanceAfterDiscarding(_ tile: Tile, from concealed: [Tile], melds: [Meld]) -> Int {
        var rest = concealed
        if let index = rest.firstIndex(of: tile) {
            rest.remove(at: index)
        }
        return ShantenEstimator.distanceToWin(concealed: rest, melds: melds)
    }

    // MARK: - Claim window

    private func claimAction(from actions: [Action], state: GameState, seat: Seat, rules: RuleSet) -> Action {
        let discard: Tile
        switch state.phase {
        case .awaitingClaims(let tile, _, _), .awaitingKangRob(let tile, _, _): discard = tile
        default: return actions.first!
        }
        let claims = actions.compactMap { action -> Claim? in
            if case .respond(_, .claim(let claim)) = action { claim } else { nil }
        }
        if claims.contains(.win) {
            return .respond(seat: seat, .claim(.win))
        }
        if case .awaitingKangRob = state.phase {
            return .respond(seat: seat, .pass)
        }

        let player = state[seat]
        let currentDistance = ShantenEstimator.distanceToWin(concealed: player.concealed, melds: player.melds)

        // Priority among meld claims: kang, then pung, then the best chow.
        let ordered = claims.sorted { claimRank($0) < claimRank($1) }
        for claim in ordered {
            let after = distanceAfterClaim(claim, discard: discard, player: player)
            let improves = after < currentDistance
            // High aggressiveness also takes break-even pung/kang claims.
            let breakEven = after == currentDistance && aggressiveness >= 0.75 && claimRank(claim) < 2
            if improves || breakEven {
                // A low-skill bot misses marginal opportunities (at most one
                // step closer) — but never a win, which returned above.
                if after >= currentDistance - 1, fumbles(state: state, seat: seat) {
                    continue
                }
                return .respond(seat: seat, .claim(claim))
            }
        }
        return .respond(seat: seat, .pass)
    }

    private func claimRank(_ claim: Claim) -> Int {
        switch claim {
        case .win: -1
        case .kang: 0
        case .pung: 1
        case .chow: 2
        }
    }

    /// Best distance after taking the claim and then making the best discard.
    private func distanceAfterClaim(_ claim: Claim, discard: Tile, player: Player) -> Int {
        var concealed = player.concealed
        var melds = player.melds

        switch claim {
        case .win:
            return 0
        case .kang:
            concealed.removeAll { $0 == discard }
            melds.append(Meld(kind: .kang, tiles: Array(repeating: discard, count: 4), isExposed: true))
            // The replacement draw isn't simulated; the 3k+1 hand estimate is
            // comparable to the pre-claim 3k+1 estimate.
            return ShantenEstimator.distanceToWin(concealed: concealed, melds: melds)
        case .pung:
            for _ in 0..<2 {
                concealed.remove(at: concealed.firstIndex(of: discard)!)
            }
            melds.append(Meld(kind: .pung, tiles: Array(repeating: discard, count: 3), isExposed: true))
        case .chow(let a, let b):
            concealed.remove(at: concealed.firstIndex(of: a)!)
            concealed.remove(at: concealed.firstIndex(of: b)!)
            melds.append(Meld(kind: .chow, tiles: [a, b, discard], isExposed: true))
        }

        // After a pung/chow the bot must discard: take the best resulting hand.
        var best = Int.max
        var seen = Set<Tile>()
        for tile in concealed.sorted() where seen.insert(tile).inserted {
            best = min(best, distanceAfterDiscarding(tile, from: concealed, melds: melds))
        }
        return best == .max ? ShantenEstimator.distanceToWin(concealed: concealed, melds: melds) : best
    }
}
