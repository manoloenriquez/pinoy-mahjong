import Foundation

public struct Wall: Codable, Sendable, Equatable {
    public private(set) var tiles: [Tile]

    public init(tiles: [Tile]) {
        self.tiles = tiles
    }

    /// Full 144-tile wall: 108 suited (3 suits × 9 ranks × 4 copies) + 36
    /// bonus tiles, Fisher–Yates shuffled through the game RNG so shuffles
    /// replay identically for a given seed.
    public static func standard(using rng: inout SeededRNG) -> Wall {
        var all: [Tile] = []
        all.reserveCapacity(144)
        for suit in Suit.allCases {
            for rank in 1...9 {
                for _ in 0..<4 {
                    all.append(.suited(suit, rank))
                }
            }
        }
        for index in 0..<36 {
            all.append(.bonus(index))
        }
        for i in stride(from: all.count - 1, through: 1, by: -1) {
            let j = Int.random(in: 0...i, using: &rng)
            all.swapAt(i, j)
        }
        return Wall(tiles: all)
    }

    public var count: Int { tiles.count }
    public var isEmpty: Bool { tiles.isEmpty }

    /// Regular turn draws come from the head.
    public mutating func drawFromHead() -> Tile? {
        tiles.isEmpty ? nil : tiles.removeFirst()
    }

    /// Replacement draws (flowers, kangs) come from the tail. v1 simplification:
    /// no physically separate dead wall is modeled.
    public mutating func drawFromTail() -> Tile? {
        tiles.popLast()
    }
}
