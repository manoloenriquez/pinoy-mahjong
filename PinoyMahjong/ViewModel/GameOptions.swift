import Foundation
import MahjongAI

/// Bot strength preset, chosen on the menu and locked for the life of a game
/// (persisted with the session so Resume keeps the game's own difficulty).
enum Difficulty: String, Codable, CaseIterable, Sendable {
    case easy, normal, hard

    var label: String {
        switch self {
        case .easy: "Easy"
        case .normal: "Normal"
        case .hard: "Hard"
        }
    }

    /// Fumble-free is 1.0; lower makes bots miss best moves (see BotPlayer.skill).
    var botSkill: Double {
        switch self {
        case .easy: 0.45
        // A competent casual player: occasionally the second-best discard.
        // Measured (Oct 2026, 400 hands each): Hard beats Normal ~60:40 and
        // Normal beats Easy ~73:27; at full skill Normal tied Hard.
        case .normal: 0.8
        case .hard: 1.0
        }
    }

    var botAggressiveness: Double {
        switch self {
        case .easy: 0.3
        case .normal: 0.5 // today's bots
        case .hard: 0.85 // takes break-even pung/kang claims, sheds terminals faster
        }
    }

    /// What each level actually changes (see docs/LAUNCH_READINESS.md):
    /// Easy fumbles and claims timidly; Normal adds tile efficiency over
    /// visible tiles; Hard adds aggressive claims and defense. No level ever
    /// reads hidden hands or the wall.
    var tracksVisibleTiles: Bool { self != .easy }
    var defends: Bool { self == .hard }

    /// The single place a bot is built for this difficulty.
    func makeBot() -> BotPlayer {
        BotPlayer(
            aggressiveness: botAggressiveness,
            skill: botSkill,
            tracksVisibleTiles: tracksVisibleTiles,
            defends: defends
        )
    }
}

/// Animation pace. Normal is the hand-tuned v1 timing; the multiplier scales
/// every scene animation and the bots' think delays together. UI preference,
/// changeable mid-game.
enum GameSpeed: String, Codable, CaseIterable, Sendable {
    case slow, normal, fast

    var label: String {
        switch self {
        case .slow: "Slow"
        case .normal: "Normal"
        case .fast: "Fast"
        }
    }

    var multiplier: Double {
        switch self {
        case .slow: 1.6
        case .normal: 1.0
        case .fast: 0.55
        }
    }

    var next: GameSpeed {
        switch self {
        case .slow: .normal
        case .normal: .fast
        case .fast: .slow
        }
    }

    var icon: String {
        switch self {
        case .slow: "tortoise.fill"
        case .normal: "figure.walk"
        case .fast: "hare.fill"
        }
    }
}

/// How much the coach gives away. Hints teach the principle and let the
/// player look for the tile; Full names it outright. UI preference only.
enum CoachMode: String, CaseIterable, Sendable {
    case off, hints, full

    var label: String {
        switch self {
        case .off: "Off"
        case .hints: "Hints"
        case .full: "Full"
        }
    }

    static let storageKey = "coachMode"

    /// Reads the stored mode, migrating the pre-launch boolean
    /// (`coachEnabled`): true → Full (what those players saw), false or
    /// missing → Off.
    static func load(from defaults: UserDefaults = .standard) -> CoachMode {
        if let raw = defaults.string(forKey: storageKey), let mode = CoachMode(rawValue: raw) {
            return mode
        }
        return defaults.bool(forKey: "coachEnabled") ? .full : .off
    }
}
