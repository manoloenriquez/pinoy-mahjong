import Foundation

public enum Seat: Int, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case east = 0, south, west, north

    /// Play is counterclockwise: each seat's successor is the player to its
    /// right, and that successor is the only seat allowed to chow its discards.
    public var next: Seat {
        Seat(rawValue: (rawValue + 1) % 4)!
    }

    public var previous: Seat {
        Seat(rawValue: (rawValue + 3) % 4)!
    }

    /// 1...3: how many turns after `other` this seat acts. Used for win-claim
    /// tie-breaks (nearer in turn order after the discarder wins).
    public func distance(after other: Seat) -> Int {
        (rawValue - other.rawValue + 4) % 4
    }

    public static func < (lhs: Seat, rhs: Seat) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct Player: Codable, Sendable, Equatable {
    public var seat: Seat
    public var concealed: [Tile]
    public var melds: [Meld]
    /// All 36 bonus tiles are uniform "flowers"; only the count matters.
    public var flowerCount: Int
    /// Discard river: tiles this player discarded that nobody claimed.
    public var discards: [Tile]

    public init(seat: Seat, concealed: [Tile] = [], melds: [Meld] = [], flowerCount: Int = 0, discards: [Tile] = []) {
        self.seat = seat
        self.concealed = concealed
        self.melds = melds
        self.flowerCount = flowerCount
        self.discards = discards
    }

    /// Total tiles in hand + melds. Between turns this is 16 + kangCount;
    /// mid-turn (after a draw or claim, before the discard) 17 + kangCount.
    public var tileCount: Int {
        concealed.count + melds.reduce(0) { $0 + $1.tiles.count }
    }

    public var kangCount: Int {
        melds.count { $0.kind == .kang }
    }
}
