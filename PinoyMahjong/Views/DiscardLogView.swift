import SwiftUI
import MahjongCore

/// Toggleable discard-history panel for the current hand, newest first. Rows
/// resolve through the view model's GameState-backed entries — this list (and
/// its clean data access) is deliberately the substrate for a future coach.
struct DiscardLogView: View {
    /// Newest first, already resolved through GameState.
    let entries: [(seat: Seat, tile: Tile)]
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Discards")
                    .font(.footnote.bold())
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().overlay(.white.opacity(0.2))

            if entries.isEmpty {
                Text("No discards yet")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.vertical, 18)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { position, entry in
                            HStack(spacing: 8) {
                                Text("\(entries.count - position).")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.45))
                                    .frame(width: 24, alignment: .trailing)
                                Text("\(SeatNames.shortName(for: entry.seat)) — \(entry.tile.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(position == 0 ? .yellow : .white.opacity(0.9))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .frame(width: 232)
        .frame(maxHeight: 250)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(.white)
    }
}
