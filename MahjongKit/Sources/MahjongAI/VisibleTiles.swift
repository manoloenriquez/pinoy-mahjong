import Foundation
import MahjongCore

/// What one seat can legitimately see: its own concealed hand and kangs,
/// every exposed meld, every discard river, and the tile currently on offer.
///
/// Fairness rule (load-bearing): `GameState` carries every player's concealed
/// hand and the wall in memory, but nothing here may read them. Other seats'
/// concealed kangs render face-down to the table, so they are hidden too.
/// `HiddenInformationTests` proves bot decisions are unchanged when that
/// hidden data is scrambled.
public struct VisibleTiles: Sendable, Equatable {
    private var counts: [Tile: Int] = [:]

    public init(state: GameState, seat: Seat) {
        let me = state[seat]
        for tile in me.concealed where !tile.isBonus {
            counts[tile, default: 0] += 1
        }
        for other in Seat.allCases {
            let player = state[other]
            for meld in player.melds {
                // Another seat's concealed kang shows as four tile backs.
                if other != seat, meld.kind == .kang, !meld.isExposed { continue }
                for tile in meld.tiles {
                    counts[tile, default: 0] += 1
                }
            }
            for tile in player.discards {
                counts[tile, default: 0] += 1
            }
        }
        switch state.phase {
        case .awaitingClaims(let tile, _, _), .awaitingKangRob(let tile, _, _):
            counts[tile, default: 0] += 1
        default:
            break
        }
    }

    /// Copies of `tile` this seat can see anywhere on the table.
    public func seen(_ tile: Tile) -> Int {
        counts[tile] ?? 0
    }

    /// Copies still unaccounted for: in the wall or in someone's hidden hand.
    public func unseen(_ tile: Tile) -> Int {
        max(0, 4 - seen(tile))
    }
}

/// Tile-efficiency and waiting helpers shared by the bots and the coach. All
/// inputs are the caller's own tiles plus `VisibleTiles`.
public enum HandAnalysis {
    /// Suited tiles that could plausibly help `concealed`: same suit, within
    /// two ranks of a held tile. Every tile that can lower distance-to-win is
    /// in this set (a tile further away can only become a new isolated pair
    /// partner of itself, which needs a copy in hand — also covered).
    static func candidateDraws(for concealed: [Tile]) -> [Tile] {
        var result = Set<Tile>()
        for tile in concealed {
            guard case .suited(let suit, let rank) = tile else { continue }
            for r in max(1, rank - 2)...min(9, rank + 2) {
                result.insert(.suited(suit, r))
            }
        }
        return result.sorted()
    }

    /// "Live acceptance": how many unseen tiles would bring this between-turn
    /// hand one step closer to winning. Higher = more ways to improve.
    public static func liveAcceptance(concealed: [Tile], melds: [Meld], visible: VisibleTiles) -> Int {
        let base = ShantenEstimator.distanceToWin(concealed: concealed, melds: melds)
        var total = 0
        for tile in candidateDraws(for: concealed) {
            let unseen = visible.unseen(tile)
            guard unseen > 0 else { continue }
            if ShantenEstimator.distanceToWin(concealed: concealed + [tile], melds: melds) < base {
                total += unseen
            }
        }
        return total
    }

    /// The tiles that would complete this between-turn hand (empty unless it
    /// is one tile from winning), in sorted order. Exact: uses the engine's
    /// win detector, not the estimate.
    public static func winningTiles(concealed: [Tile], melds: [Meld], rules: RuleSet) -> [Tile] {
        candidateDraws(for: concealed).filter { tile in
            WinDetector.decompose(concealed: concealed + [tile], melds: melds, rules: rules) != nil
        }
    }
}
