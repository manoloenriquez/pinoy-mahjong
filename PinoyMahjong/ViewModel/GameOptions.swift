import Foundation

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
        case .normal: 1.0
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
