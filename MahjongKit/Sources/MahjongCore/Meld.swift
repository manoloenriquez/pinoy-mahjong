import Foundation

public enum MeldKind: String, Codable, Sendable, Hashable {
    case pung, chow, kang
}

public struct Meld: Hashable, Codable, Sendable {
    public var kind: MeldKind
    /// Stored sorted so equality and decomposition comparisons are canonical.
    public private(set) var tiles: [Tile]
    /// True when the meld locked face-up by claiming another player's discard
    /// (or promoting such a pung). A kang declared entirely from one's own
    /// draws stays `false`, so the all-up (fully concealed) ambition can still
    /// apply. Simplest interpretation of "exposed"; house rules vary here.
    public var isExposed: Bool

    public init(kind: MeldKind, tiles: [Tile], isExposed: Bool) {
        self.kind = kind
        self.tiles = tiles.sorted()
        self.isExposed = isExposed
    }
}
