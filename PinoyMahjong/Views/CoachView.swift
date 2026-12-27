import SwiftUI
import MahjongAI

/// Compact coach panel: recommendation headline, one-line reason, and an
/// occasional one-time beginner tip. All wording flows through CoachPhrases.
struct CoachView: View {
    let advice: CoachAdvice
    let tip: String?
    /// Full mode (or after "Show me"): name the move. Hints: principle only.
    let showsPick: Bool
    let onReveal: () -> Void
    /// Fired when a tip is actually on screen — that is the moment it counts
    /// as "seen", never when it was merely computed.
    let onTipShown: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "graduationcap.fill")
                    .accessibilityHidden(true)
                Text(showsPick ? CoachPhrases.headline(for: advice) : "Coach hint")
                    .font(.subheadline.bold())
            }
            Text(showsPick ? CoachPhrases.reason(for: advice) : CoachPhrases.principle(for: advice))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            if !showsPick {
                Button(action: onReveal) {
                    Label("Show me", systemImage: "eye")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .accessibilityHint("Reveals the tile the coach recommends")
            }
            if let tip {
                Divider().overlay(.white.opacity(0.25))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "lightbulb.fill")
                        .accessibilityHidden(true)
                    Text(tip)
                }
                .font(.caption2.italic())
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                // `.id(tip)` re-runs onAppear when the text changes while the
                // panel stays up (a new tip landing over an old one).
                .id(tip)
                .onAppear(perform: onTipShown)
            }
        }
        .padding(12)
        .frame(maxWidth: 250, alignment: .leading)
        .background(
            Color(red: 0.05, green: 0.22, blue: 0.24).opacity(0.92),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(red: 0.25, green: 0.85, blue: 0.8).opacity(0.7), lineWidth: 1.5)
        )
        .foregroundStyle(.white)
    }
}
