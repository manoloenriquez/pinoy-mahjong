import Foundation

public struct WinDecomposition: Codable, Sendable, Equatable, Hashable {
    /// Exactly two identical tiles (the eye).
    public var pair: [Tile]
    /// Exactly five sets: declared melds plus concealed sets found by the search.
    public var sets: [Meld]

    public init(pair: [Tile], sets: [Meld]) {
        self.pair = pair
        self.sets = sets
    }
}

public enum WinDetector {
    /// Backtracking search for the only winning shape: 5 sets + 1 pair.
    ///
    /// Tile-count invariant: a base winning hand is 17 tiles, and each kang
    /// adds one (declaring a kang draws a replacement), so a valid win holds
    /// exactly `17 + kangCount` tiles across concealed hand + melds. Anything
    /// else is rejected before searching.
    ///
    /// Returns the chosen decomposition, or nil if the hand does not win.
    /// Deterministic tie-break: tiles are scanned in sorted order and pungs
    /// are tried before chows, so an ambiguous hand always yields the same
    /// decomposition.
    public static func decompose(concealed: [Tile], melds: [Meld], rules: RuleSet = .standard) -> WinDecomposition? {
        // Extension point: wild-tile substitution would hook in here. v1
        // deliberately implements none of it.
        precondition(!rules.jokerEnabled, "Joker/wild tiles are out of scope for v1")

        guard !concealed.contains(where: \.isBonus) else { return nil }
        guard melds.count <= 5 else { return nil }

        let kangCount = melds.count { $0.kind == .kang }
        let totalTiles = concealed.count + melds.reduce(0) { $0 + $1.tiles.count }
        guard totalTiles == 17 + kangCount else { return nil }

        let neededSets = 5 - melds.count
        guard concealed.count == neededSets * 3 + 2 else { return nil }

        let sorted = concealed.sorted()
        // Try each distinct tile as the pair, in sorted order.
        var index = 0
        while index < sorted.count {
            let candidate = sorted[index]
            let copies = sorted[index...].prefix(while: { $0 == candidate }).count
            if copies >= 2 {
                var rest = sorted
                rest.removeSubrange(index..<(index + 2))
                if let sets = formSets(rest) {
                    return WinDecomposition(pair: [candidate, candidate], sets: melds + sets)
                }
            }
            index += copies
        }
        return nil
    }

    /// Every distinct way to read the hand as 5 sets + 1 pair, in the same
    /// deterministic order the search uses (pair candidates in sorted order,
    /// pungs before chows), so `allDecompositions(...).first` always equals
    /// `decompose(...)`. Scoring picks the best of these: one hand can be
    /// worth different markers depending on the reading (1-1-1 2-2-2 3-3-3
    /// is three pungs OR three 1-2-3 chows).
    public static func allDecompositions(concealed: [Tile], melds: [Meld], rules: RuleSet = .standard) -> [WinDecomposition] {
        precondition(!rules.jokerEnabled, "Joker/wild tiles are out of scope for v1")

        guard !concealed.contains(where: \.isBonus) else { return [] }
        guard melds.count <= 5 else { return [] }

        let kangCount = melds.count { $0.kind == .kang }
        let totalTiles = concealed.count + melds.reduce(0) { $0 + $1.tiles.count }
        guard totalTiles == 17 + kangCount else { return [] }

        let neededSets = 5 - melds.count
        guard concealed.count == neededSets * 3 + 2 else { return [] }

        let sorted = concealed.sorted()
        var results: [WinDecomposition] = []
        var index = 0
        while index < sorted.count {
            let candidate = sorted[index]
            let copies = sorted[index...].prefix(while: { $0 == candidate }).count
            if copies >= 2 {
                var rest = sorted
                rest.removeSubrange(index..<(index + 2))
                for sets in allSetLists(rest) {
                    let decomposition = WinDecomposition(pair: [candidate, candidate], sets: melds + sets)
                    if !results.contains(decomposition) {
                        results.append(decomposition)
                    }
                }
            }
            index += copies
        }
        return results
    }

    /// All set lists covering `tiles` exactly. Same peel order as `formSets`.
    private static func allSetLists(_ tiles: [Tile]) -> [[Meld]] {
        guard let first = tiles.first else { return [[]] }
        var results: [[Meld]] = []

        let copies = tiles.prefix(while: { $0 == first }).count
        if copies >= 3 {
            var rest = tiles
            rest.removeSubrange(0..<3)
            let pung = Meld(kind: .pung, tiles: [first, first, first], isExposed: false)
            for sets in allSetLists(rest) {
                results.append([pung] + sets)
            }
        }

        if case .suited(let suit, let rank) = first, rank <= 7 {
            let second = Tile.suited(suit, rank + 1)
            let third = Tile.suited(suit, rank + 2)
            if let i2 = tiles.firstIndex(of: second), let i3 = tiles.firstIndex(of: third) {
                var rest = tiles
                rest.remove(at: i3)
                rest.remove(at: i2)
                rest.removeFirst()
                let chow = Meld(kind: .chow, tiles: [first, second, third], isExposed: false)
                for sets in allSetLists(rest) {
                    results.append([chow] + sets)
                }
            }
        }
        return results
    }

    /// Peels the smallest remaining tile into a pung (preferred) or the chow
    /// it starts, recursing on the remainder. Input must be sorted.
    private static func formSets(_ tiles: [Tile]) -> [Meld]? {
        guard let first = tiles.first else { return [] }

        let copies = tiles.prefix(while: { $0 == first }).count
        if copies >= 3 {
            var rest = tiles
            rest.removeSubrange(0..<3)
            if let sets = formSets(rest) {
                return [Meld(kind: .pung, tiles: [first, first, first], isExposed: false)] + sets
            }
        }

        if case .suited(let suit, let rank) = first, rank <= 7 {
            let second = Tile.suited(suit, rank + 1)
            let third = Tile.suited(suit, rank + 2)
            if let i2 = tiles.firstIndex(of: second), let i3 = tiles.firstIndex(of: third) {
                var rest = tiles
                // Remove from the back so earlier indices stay valid.
                rest.remove(at: i3)
                rest.remove(at: i2)
                rest.removeFirst()
                if let sets = formSets(rest) {
                    return [Meld(kind: .chow, tiles: [first, second, third], isExposed: false)] + sets
                }
            }
        }

        return nil
    }
}
