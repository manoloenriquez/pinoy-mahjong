import SwiftUI
import MahjongCore
import MahjongAI

/// VoiceOver surface for the SpriteKit board (NFR-15/18). The scene draws
/// pixels only, so this near-invisible layer publishes the table as a handful
/// of accessibility elements laid out where the seats sit: a table summary
/// across the top, one element per opponent (top, left, right), and an
/// adjustable "Your hand" element along the bottom that moves the selection
/// tile by tile. Committing the move stays with the real Discard / Win / Kang
/// buttons in the action bar — they are ordinary SwiftUI controls — so this
/// element is adjustable-only and never mixes in a button trait.
///
/// It never handles touch (`allowsHitTesting(false)` at the call site), holds
/// no state, and reads everything from the view model — so it can't drift
/// from what the board shows. Wording routes through `TileDisplay` and
/// `SeatNames` like every other text surface.
struct BoardAccessibilityOverlay: View {
    let viewModel: GameViewModel

    /// Fully transparent content can be dropped from the accessibility tree
    /// on some iOS versions; an imperceptible fill keeps the elements real.
    private var element: some View {
        Color.black.opacity(0.001)
    }

    var body: some View {
        VStack(spacing: 0) {
            tableElement
                .frame(maxWidth: .infinity)
                .frame(height: 44)
            opponentElement(viewModel.localSeat.next.next) // across
                .frame(maxWidth: .infinity)
                .frame(height: 56)
            HStack(spacing: 0) {
                opponentElement(viewModel.localSeat.previous) // left
                    .frame(width: 90)
                Spacer()
                opponentElement(viewModel.localSeat.next) // right
                    .frame(width: 90)
            }
            .frame(maxHeight: .infinity)
            handElement
                .frame(maxWidth: .infinity)
                .frame(height: 96)
        }
    }

    // MARK: - Elements

    private var tableElement: some View {
        element
            .accessibilityElement()
            .accessibilityLabel("Table")
            .accessibilityValue(tableSummary)
    }

    private func opponentElement(_ seat: Seat) -> some View {
        element
            .accessibilityElement()
            .accessibilityLabel(SeatNames.name(for: seat))
            .accessibilityValue(opponentSummary(seat))
    }

    private var handElement: some View {
        element
            .accessibilityElement()
            .accessibilityLabel("Your hand")
            .accessibilityValue(handSummary)
            .accessibilityHint(viewModel.isHumanTurn
                ? "Swipe up or down to choose a tile, then use the Discard button"
                : "")
            .accessibilityAdjustableAction { direction in
                let slots = viewModel.handSlots
                guard !slots.isEmpty else { return }
                let current = viewModel.selectedHandTile.flatMap { slots.firstIndex(of: $0) }
                let target: Int = switch direction {
                case .increment: min((current ?? -1) + 1, slots.count - 1)
                case .decrement: max((current ?? slots.count) - 1, 0)
                @unknown default: current ?? 0
                }
                viewModel.selectHandSlot(slots[target])
            }
    }

    // MARK: - Summaries

    private static let windNames: [Seat: String] = [.east: "East", .south: "South", .west: "West", .north: "North"]

    private var tableSummary: String {
        guard let state = viewModel.state else { return "No game" }
        var parts = [
            "\(Self.windNames[state.roundWind] ?? "") round",
            "dealer \(SeatNames.name(for: state.dealer))",
            "\(state.wall.count) tiles in the wall",
        ]
        if viewModel.claimPrompt != nil {
            parts.append("claim decision open")
        } else if viewModel.isHumanTurn {
            parts.append("your turn to discard")
        } else if let actor = GameRunner.actingSeat(in: state) {
            parts.append(actor == viewModel.localSeat ? "waiting on you" : "\(SeatNames.name(for: actor)) to act")
        } else if case .finished = state.phase {
            parts.append("hand over")
        }
        return parts.joined(separator: ", ")
    }

    private func opponentSummary(_ seat: Seat) -> String {
        guard let state = viewModel.state else { return "" }
        let player = state[seat]
        let exposed = player.melds.count { $0.isExposed }
        let concealed = player.melds.count - exposed
        var parts = [
            "\(exposed) exposed \(exposed == 1 ? "set" : "sets")",
            "\(player.flowerCount) \(player.flowerCount == 1 ? "flower" : "flowers")",
            "\(player.discards.count) \(player.discards.count == 1 ? "discard" : "discards")",
        ]
        if concealed > 0 {
            parts.append("\(concealed) concealed \(concealed == 1 ? "kang" : "kangs")")
        }
        if let last = player.discards.last {
            parts.append("last discard \(last.displayName)")
        }
        if state.dealer == seat {
            parts.append("dealer")
        }
        return parts.joined(separator: ", ")
    }

    private var handSummary: String {
        let slots = viewModel.handSlots
        guard !slots.isEmpty else { return "No tiles" }
        if let selected = viewModel.selectedHandTile, let index = slots.firstIndex(of: selected) {
            return "Tile \(index + 1) of \(slots.count), \(selected.tile.displayName), selected"
        }
        return "\(slots.count) tiles: " + slots.map(\.tile.displayName).joined(separator: ", ")
    }
}
