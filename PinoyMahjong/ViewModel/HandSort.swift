import Foundation
import MahjongCore

/// Hand display ordering. Pure display state: the mode lives in the view model
/// (persisted in UserDefaults, never in `GameState`), and reordering can't
/// affect play because tile selection resolves by tile identity, not by row
/// position.
enum HandSortMode: String, CaseIterable {
    case suit
    case sets

    /// Shown on the sort control so the active mode is never a mystery.
    var label: String {
        switch self {
        case .suit: "Suit"
        case .sets: "Sets"
        }
    }

    var next: HandSortMode {
        self == .suit ? .sets : .suit
    }
}

enum HandSort {
    static func order(_ tiles: [Tile], mode: HandSortMode) -> [Tile] {
        switch mode {
        case .suit: tiles.sorted()
        case .sets: setsOrder(tiles)
        }
    }

    /// Greedy shape grouping so the hand's structure reads at a glance:
    /// completed pungs and chows first, then partials (pairs, adjacent runs,
    /// gapped runs), isolated tiles last; groups and leftovers each in
    /// suit/rank order. Deterministic (operates on the sorted hand) and
    /// display-only — a readability aid, not the engine's win decomposition.
    private static func setsOrder(_ tiles: [Tile]) -> [Tile] {
        var pool = tiles.sorted()
        var completed: [[Tile]] = []
        var partial: [[Tile]] = []

        func extract(_ group: [Tile]) -> Bool {
            var scratch = pool
            for tile in group {
                guard let index = scratch.firstIndex(of: tile) else { return false }
                scratch.remove(at: index)
            }
            pool = scratch
            return true
        }

        func distinctSuited() -> [Tile] {
            var seen = Set<Tile>()
            return pool.filter { !$0.isBonus && seen.insert($0).inserted }
        }

        // Completed pungs, then completed chows (repeat until none extract, so
        // e.g. two copies of the same chow both group).
        for tile in distinctSuited() where pool.count(where: { $0 == tile }) >= 3 {
            _ = extract([tile, tile, tile])
            completed.append([tile, tile, tile])
        }
        var found = true
        while found {
            found = false
            for tile in distinctSuited() {
                guard case .suited(let suit, let rank) = tile, rank <= 7 else { continue }
                let run = [tile, Tile.suited(suit, rank + 1), Tile.suited(suit, rank + 2)]
                if extract(run) {
                    completed.append(run)
                    found = true
                    break
                }
            }
        }

        // Partials: pairs, adjacent two-of-a-run, then gapped runs.
        for tile in distinctSuited() where pool.count(where: { $0 == tile }) >= 2 {
            _ = extract([tile, tile])
            partial.append([tile, tile])
        }
        for gap in [1, 2] {
            found = true
            while found {
                found = false
                for tile in distinctSuited() {
                    guard case .suited(let suit, let rank) = tile, rank + gap <= 9 else { continue }
                    let pairTiles = [tile, Tile.suited(suit, rank + gap)]
                    if extract(pairTiles) {
                        partial.append(pairTiles)
                        found = true
                        break
                    }
                }
            }
        }

        let sortGroups: ([[Tile]]) -> [[Tile]] = { groups in
            groups.sorted { ($0.first ?? .bonus(0)) < ($1.first ?? .bonus(0)) }
        }
        return sortGroups(completed).flatMap { $0 }
            + sortGroups(partial).flatMap { $0 }
            + pool.sorted()
    }
}
