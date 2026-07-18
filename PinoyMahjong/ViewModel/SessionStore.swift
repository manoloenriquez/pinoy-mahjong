import Foundation
import MahjongCore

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

    init(game: GameState, markers: [Int] = [0, 0, 0, 0], handsPlayed: Int = 0, dealPasses: Int = 0) {
        self.game = game
        self.markers = markers
        self.handsPlayed = handsPlayed
        self.dealPasses = dealPasses
    }
}

enum SessionStore {
    private static var fileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("PinoyMahjong", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("session.json")
    }

    static func save(_ session: SessionState) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func load() -> SessionState? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SessionState.self, from: data)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static var hasSession: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }
}
