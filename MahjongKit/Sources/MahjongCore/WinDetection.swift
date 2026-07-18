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
