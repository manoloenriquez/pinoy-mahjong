import Foundation
import MahjongCore

/// Cheap distance-to-win ("shanten-style") estimator.
///
/// Approximation model: the hand needs `5 - melds.count` set slots plus one
/// eye. A slot filled by a complete set scores 2, by a partial set (pair or
/// two tiles of a would-be run) scores 1, and the eye scores 1. The distance
/// is how far the best fill falls short of the perfect score `2*slots + 1` —
/// i.e. roughly the number of tile swaps still needed. A memoized backtracking
/// search maximizes the fill; this is a good-but-not-exact approximation
/// (it ignores wall availability and some rare overlap cases), which is all
/// the bots need.
public enum ShantenEstimator {

    /// 0 = complete winning hand, 1 = waiting (one tile away), and so on.
    /// Works for both mid-turn (3k+2 tiles) and between-turn (3k+1) hands.
    public static func distanceToWin(concealed: [Tile], melds: [Meld]) -> Int {
        let slots = 5 - melds.count
        guard slots >= 0 else { return 0 }
        let tiles = concealed.filter { !$0.isBonus }.sorted()
        let perfect = 2 * slots + 1
        var memo: [Key: Int] = [:]
        let best = bestScore(tiles, slots: slots, eyeNeeded: true, memo: &memo)
        return max(0, perfect - best)
    }

    private struct Key: Hashable {
        let tiles: [Tile]
        let slots: Int
        let eyeNeeded: Bool
    }

    private static func bestScore(_ tiles: [Tile], slots: Int, eyeNeeded: Bool, memo: inout [Key: Int]) -> Int {
        guard let first = tiles.first else { return 0 }
        let key = Key(tiles: tiles, slots: slots, eyeNeeded: eyeNeeded)
        if let cached = memo[key] { return cached }

        // Skip: first tile stays floating.
        var best = bestScore(Array(tiles.dropFirst()), slots: slots, eyeNeeded: eyeNeeded, memo: &memo)

        let copies = tiles.prefix(while: { $0 == first }).count

        if eyeNeeded, copies >= 2 {
            var rest = tiles
            rest.removeSubrange(0..<2)
            best = max(best, 1 + bestScore(rest, slots: slots, eyeNeeded: false, memo: &memo))
        }

        if slots > 0 {
            if copies >= 3 {
                var rest = tiles
                rest.removeSubrange(0..<3)
                best = max(best, 2 + bestScore(rest, slots: slots - 1, eyeNeeded: eyeNeeded, memo: &memo))
            }
            if copies >= 2 {
                // Partial pair aiming to become a pung.
                var rest = tiles
                rest.removeSubrange(0..<2)
                best = max(best, 1 + bestScore(rest, slots: slots - 1, eyeNeeded: eyeNeeded, memo: &memo))
            }
            if case .suited(let suit, let rank) = first {
                let next = Tile.suited(suit, rank + 1)
                let skip = Tile.suited(suit, rank + 2)
                let iNext = rank <= 8 ? tiles.firstIndex(of: next) : nil
                let iSkip = rank <= 7 ? tiles.firstIndex(of: skip) : nil

                if let iNext, let iSkip {
                    var rest = tiles
                    rest.remove(at: iSkip)
                    rest.remove(at: iNext)
                    rest.removeFirst()
                    best = max(best, 2 + bestScore(rest, slots: slots - 1, eyeNeeded: eyeNeeded, memo: &memo))
                }
                if let iNext {
                    var rest = tiles
                    rest.remove(at: iNext)
                    rest.removeFirst()
                    best = max(best, 1 + bestScore(rest, slots: slots - 1, eyeNeeded: eyeNeeded, memo: &memo))
                }
                if let iSkip {
                    var rest = tiles
                    rest.remove(at: iSkip)
                    rest.removeFirst()
                    best = max(best, 1 + bestScore(rest, slots: slots - 1, eyeNeeded: eyeNeeded, memo: &memo))
                }
            }
        }

        memo[key] = best
        return best
    }
}
