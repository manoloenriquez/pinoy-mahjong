import SwiftUI
import MahjongAI

/// Compact coach panel: recommendation headline, one-line reason, and an
/// occasional one-time beginner tip. All wording flows through CoachPhrases.
struct CoachView: View {
    let advice: CoachAdvice
    let tip: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "graduationcap.fill")
                    .accessibilityHidden(true)
                Text(CoachPhrases.headline(for: advice))
                    .font(.subheadline.bold())
            }
            Text(CoachPhrases.reason(for: advice))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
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
