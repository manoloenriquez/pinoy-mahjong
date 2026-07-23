import Foundation
import MahjongCore
import MahjongAI

// The single source of tile/suit wording for every prose surface — action
// labels, discard log, claim prompt, and the future coach. App-side extensions
// on the frozen engine types: vocabulary is a presentation concern, so the
// engine stays untouched. Filipino table vernacular throughout: Balls, Sticks,
// Characters, Flower.

extension Suit {
    /// Plural base form used in prose ("5 Balls").
    var displayName: String {
        switch self {
        case .dots: "Balls"
        case .bamboo: "Sticks"
        case .characters: "Characters"
        }
    }

    var singularDisplayName: String {
        switch self {
        case .dots: "Ball"
        case .bamboo: "Stick"
        case .characters: "Character"
        }
    }

    /// Corner-index mark. One distinct glyph per suit so tiles read in
    /// greyscale and for color-blind players — never color alone.
    var cornerMark: String {
        switch self {
        case .dots: "●"
        case .bamboo: "|"
        case .characters: "萬"
        }
    }
}

extension Tile {
    /// Full prose name: "1 Ball", "5 Balls", "9 Characters"; bonus → "Flower".
    var displayName: String {
        switch self {
        case .suited(let suit, let rank):
            "\(rank) \(rank == 1 ? suit.singularDisplayName : suit.displayName)"
        case .bonus:
            "Flower"
        }
    }

    /// Compact corner-index form ("5●", "7|", "3萬") — the one surface where
    /// abbreviation is allowed, because it sits on top of the pictorial face.
    var cornerIndex: String {
        switch self {
        case .suited(let suit, let rank): "\(rank)\(suit.cornerMark)"
        case .bonus: "✿"
        }
    }
}

extension Meld {
    /// Compact set name: chows use the joined run form ("4-5-6 Sticks");
    /// pungs/kangs name their tile ("3 Characters").
    var displayName: String {
        guard let first = tiles.first, let suit = first.suit else { return "Flower" }
        switch kind {
        case .chow:
            let ranks = tiles.compactMap(\.rank).sorted().map(String.init).joined(separator: "-")
            return "\(ranks) \(suit.displayName)"
        case .pung, .kang:
            return first.displayName
        }
    }
}

/// Words the coach's structured advice. Same single-source rule as the rest
/// of the vocabulary: every coach surface reads from here.
enum CoachPhrases {
    static func headline(for advice: CoachAdvice) -> String {
        switch advice.move {
        case .discard(let tile): "Discard \(tile.displayName)"
        case .declareWin: "Declare your win!"
        case .declareKang(let tile): "Kang the \(tile.displayName)"
        case .claim(.win): "Claim the win!"
        case .claim(.pung): "Take the Pung"
        case .claim(.kang): "Take the Kang"
        case .claim(.chow): "Take the Chow"
        case .pass: "Pass on this one"
        }
    }

    static func reason(for advice: CoachAdvice) -> String {
        var parts: [String] = []
        for fact in advice.rationale {
            switch fact {
            case .winningHand:
                parts.append("Your hand is complete — 5 sets and a pair!")
            case .keepsBestDistance(let distance):
                switch distance {
                case 0: parts.append("You'll be waiting on your final tile.")
                case 1: parts.append("You'll be just 1 tile from winning.")
                default: parts.append("You'll be \(distance) tiles from winning.")
                }
            case .isolatedTile:
                parts.append("It's isolated — nothing nearby connects to it.")
            case .terminalTile:
                parts.append("Edge tiles (1s and 9s) fit fewer runs.")
            case .completesSet(let kind):
                let name = switch kind {
                case .pung: "triple"
                case .chow: "run"
                case .kang: "four of a kind"
                }
                parts.append("It finishes a \(name) right away.")
            case .claimDoesNotHelp:
                parts.append("Taking it wouldn't bring you any closer to winning.")
            case .kangBanksSet:
                parts.append("Four of a kind banks a whole set and draws you a fresh tile.")
            }
        }
        return parts.joined(separator: " ")
    }

    // One-time beginner tips, keyed so each shows exactly once (UserDefaults).
    static let tips: [String: String] = [
        "goal": "Goal: build 5 sets (runs or triples) plus a pair — 17 tiles wins.",
        "claims": "You can claim another player's discard to finish a set. Chow works only on the player to your left.",
        "kang": "Four of a kind is a Kang — it banks a set and you draw a replacement tile.",
        "kangrob": "Someone is upgrading a Pung to a Kang. If that fourth tile completes your hand, you can rob it — and win.",
    ]
}

/// Sentence builder for the transient action labels ("Marlon discards
/// 5 Balls", "You pung 3 Characters"). One place for wording and for the
/// You/they verb agreement.
@MainActor
enum ActionPhrases {
    private static func verb(_ base: String, seat: Seat) -> String {
        seat == SeatNames.localSeat ? base : base + "s"
    }

    static func discards(seat: Seat, tile: Tile) -> String {
        "\(SeatNames.name(for: seat)) \(verb("discard", seat: seat)) \(tile.displayName)"
    }

    static func melds(seat: Seat, meld: Meld) -> String {
        let action = switch meld.kind {
        case .pung: "pung"
        case .chow: "chow"
        case .kang: "kang"
        }
        return "\(SeatNames.name(for: seat)) \(verb(action, seat: seat)) \(meld.displayName)"
    }

    static func drawsFlower(seat: Seat) -> String {
        "\(SeatNames.name(for: seat)) \(verb("draw", seat: seat)) a flower"
    }

    static func upgradesKang(seat: Seat, tile: Tile) -> String {
        "\(SeatNames.name(for: seat)) \(verb("upgrade", seat: seat)) a Pung to Kang — \(tile.displayName)"
    }

    static func robbedKang(winner: Seat, from declarer: Seat) -> String {
        "\(SeatNames.name(for: winner)) robbed \(possessive(declarer)) Kang!"
    }

    private static func possessive(_ seat: Seat) -> String {
        let name = SeatNames.name(for: seat)
        return name == "You" ? "your" : "\(name)'s"
    }
}
