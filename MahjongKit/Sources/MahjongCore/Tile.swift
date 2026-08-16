import Foundation

public enum Suit: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case dots, bamboo, characters

    public var order: Int {
        switch self {
        case .dots: 0
        case .bamboo: 1
        case .characters: 2
        }
    }

    public static func < (lhs: Suit, rhs: Suit) -> Bool { lhs.order < rhs.order }
}

public enum Tile: Hashable, Codable, Sendable, Comparable {
    /// Suited tile, rank 1...9. Ranks are validated at wall construction and
    /// parsing; the engine never fabricates out-of-range ranks.
    case suited(Suit, Int)
    /// Bonus tile (wind/dragon/season/flower). Filipino play treats all 36
    /// uniformly as "flowers": never part of a playing hand, only counted.
    /// The index (0..<36) exists solely for identity/Codable stability.
    case bonus(Int)

    public var suit: Suit? {
        if case .suited(let s, _) = self { s } else { nil }
    }

    public var rank: Int? {
        if case .suited(_, let r) = self { r } else { nil }
    }

    public var isBonus: Bool {
        if case .bonus = self { true } else { false }
    }

    private var sortKey: Int {
        switch self {
        case .suited(let s, let r): s.order * 9 + (r - 1)
        case .bonus(let i): 27 + i
        }
    }

    public static func < (lhs: Tile, rhs: Tile) -> Bool { lhs.sortKey < rhs.sortKey }
}

extension Tile {
    /// Parses compact test/debug notation: "<rank><suit>" tokens separated by
    /// whitespace, suit ∈ {D=dots, B=bamboo, C=characters}. E.g. "1D 5B 9C".
    public static func tiles(_ notation: String) -> [Tile] {
        notation.split(whereSeparator: \.isWhitespace).map { token in
            precondition(token.count == 2, "Bad tile token: \(token)")
            let rank = Int(String(token.first!))
            let suit: Suit? = switch token.last! {
            case "D": .dots
            case "B": .bamboo
            case "C": .characters
            default: nil
            }
            guard let rank, (1...9).contains(rank), let suit else {
                preconditionFailure("Bad tile token: \(token)")
            }
            return .suited(suit, rank)
        }
    }

    /// Debug/notation form, e.g. "5B"; bonus tiles render as "F<index>".
    public var notation: String {
        switch self {
        case .suited(let s, let r):
            let letter = switch s {
            case .dots: "D"
            case .bamboo: "B"
            case .characters: "C"
            }
            return "\(r)\(letter)"
        case .bonus(let i):
            return "F\(i)"
        }
    }
}

extension Array where Element == Tile {
    /// Removes the first occurrence of each tile in `tiles`, in order.
    ///
    /// Callers guarantee every tile is present (claim legality is checked
    /// before any hand mutation), so a missing tile is an engine invariant
    /// violation and traps rather than silently continuing.
    public mutating func removeFirstOccurrences(of tiles: some Sequence<Tile>) {
        for tile in tiles {
            guard let index = firstIndex(of: tile) else {
                preconditionFailure("Tile \(tile.notation) not present to remove")
            }
            remove(at: index)
        }
    }
}
