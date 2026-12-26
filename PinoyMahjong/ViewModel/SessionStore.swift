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
struct SessionState: Codable, Sendable, Equatable {
    /// Bump when a change would make an older build misread the file. Older
    /// saves (no key, or a lower number) still load through the tolerant
    /// decoder below; a HIGHER number means a newer app wrote it, which is
    /// treated as unreadable so Resume never offers a save it can't honor.
    static let currentVersion = 2

    var version: Int = SessionState.currentVersion
    var game: GameState
    /// Accumulated markers per seat (indexed by Seat.rawValue).
    var markers: [Int]
    var handsPlayed: Int
    /// How many times the deal has passed to the right. Every four passes the
    /// round wind advances E→S→W→N (see `HandRotation` in MahjongCore).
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
    // (they default). Encoding stays synthesized (and writes `version`).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard version <= Self.currentVersion else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: [CodingKeys.version],
                debugDescription: "Save written by a newer app (format \(version) > \(Self.currentVersion))"
            ))
        }
        game = try container.decode(GameState.self, forKey: .game)
        markers = try container.decode([Int].self, forKey: .markers)
        handsPlayed = try container.decode(Int.self, forKey: .handsPlayed)
        dealPasses = try container.decode(Int.self, forKey: .dealPasses)
        discardLog = try container.decodeIfPresent([DiscardRef].self, forKey: .discardLog) ?? []
        difficulty = try container.decodeIfPresent(Difficulty.self, forKey: .difficulty) ?? .normal
        // Decodable is not the same as playable: resuming a damaged file
        // would trap in the engine or the scoreboard (so would counting up
        // from a number near Int.max).
        guard game.isWellFormed(), markers.count == Seat.allCases.count,
              (markers + [handsPlayed, dealPasses]).allSatisfy((0...1_000_000).contains) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "Save is damaged"
            ))
        }
    }
}

enum SessionStore {
    /// Resolve and create the support directory once. Internal (not private)
    /// so tests can plant malformed files at the real location.
    static let fileURL: URL = {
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

    /// nil when there is no save OR the file cannot be read as a session. An
    /// unreadable file (corrupt, or written by a newer app) is deleted on the
    /// spot: the menu must never offer a Resume that can't do anything
    /// (NFR-06), and the player's next New Game writes a fresh file anyway.
    static func load() -> SessionState? {
        PerformanceTrace.measure("Session Load") {
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            if let session = try? JSONDecoder().decode(SessionState.self, from: data) {
                return session
            }
            clear()
            return nil
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// True only for a save that will actually resume. Decodes the file (a
    /// few KB) rather than testing existence, so a dead file is never shown
    /// as Resume; the decode is cheap relative to a SwiftUI menu pass.
    static var hasSession: Bool {
        load() != nil
    }
}
