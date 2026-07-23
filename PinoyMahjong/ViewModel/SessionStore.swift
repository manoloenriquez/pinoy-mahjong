import Foundation
import MahjongCore

/// A reference to one settled discard: seat + index into that seat's river.
/// Display metadata only — the tile itself is always resolved through
/// `GameState`, so log content can never drift from engine truth.
struct DiscardRef: Codable, Equatable, Sendable {
    var seat: Seat
    var index: Int
}

/// Everything needed to restore a play session: the in-progress hand plus the
/// cross-hand scoreboard. `GameState` is Codable and deterministic, so saving
/// after every committed action makes force-quit resume exact.
struct SessionState: Codable, Sendable {
    var game: GameState
    /// Accumulated markers per seat (indexed by Seat.rawValue).
    var markers: [Int]
    var handsPlayed: Int
    /// How many times the deal has passed to the right. Every four passes the
    /// round wind advances E→S→W→N (simplest interpretation of "a round is
    /// four hands"; flagged).
    var dealPasses: Int
    /// Chronological order of the current hand's settled discards. Global
    /// order across the four per-seat rivers is NOT derivable from `GameState`
    /// alone, so this ordering metadata is persisted here (never inside
    /// `GameState`); each ref still resolves its tile through `GameState`.
    var discardLog: [DiscardRef]
    /// The difficulty this game was started at — Resume restores it no matter
    /// what the menu currently shows.
    var difficulty: Difficulty

    init(game: GameState, markers: [Int] = [0, 0, 0, 0], handsPlayed: Int = 0, dealPasses: Int = 0, discardLog: [DiscardRef] = [], difficulty: Difficulty = .normal) {
        self.game = game
        self.markers = markers
        self.handsPlayed = handsPlayed
        self.dealPasses = dealPasses
        self.discardLog = discardLog
        self.difficulty = difficulty
    }

    // Custom decode so saves written before newer fields existed still load
    // (they default). Encoding stays synthesized.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        game = try container.decode(GameState.self, forKey: .game)
        markers = try container.decode([Int].self, forKey: .markers)
        handsPlayed = try container.decode(Int.self, forKey: .handsPlayed)
        dealPasses = try container.decode(Int.self, forKey: .dealPasses)
        discardLog = try container.decodeIfPresent([DiscardRef].self, forKey: .discardLog) ?? []
        difficulty = try container.decodeIfPresent(Difficulty.self, forKey: .difficulty) ?? .normal
    }
}

enum SessionStore {
    /// Resolve and create the support directory once. SwiftUI asks
    /// `hasSession` several times while laying out the menu; doing filesystem
    /// setup on every read needlessly adds work to that hot path.
    private static let fileURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("PinoyMahjong", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("session.json")
    }()

    static func save(_ session: SessionState) {
        PerformanceTrace.measure("Session Save") {
            guard let data = try? JSONEncoder().encode(session) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func load() -> SessionState? {
        PerformanceTrace.measure("Session Load") {
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            return try? JSONDecoder().decode(SessionState.self, from: data)
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static var hasSession: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }
}
