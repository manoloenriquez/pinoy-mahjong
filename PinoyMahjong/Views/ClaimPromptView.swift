import SwiftUI
import MahjongCore
import MahjongAI

/// Bottom overlay listing only the legal claims (plus Pass). No timer in v1 —
/// the game waits for the tap. With the coach on, its pick wears a 🎓 ring.
struct ClaimPromptView: View {
    let prompt: GameViewModel.ClaimPrompt
    let viewModel: GameViewModel

    private var recommended: CoachAdvice.Move? {
        viewModel.coachEnabled ? viewModel.coachAdvice?.move : nil
    }

    private var recommendation: CoachAdvice? {
        guard viewModel.coachEnabled else { return nil }
        return viewModel.coachAdvice
    }

    var body: some View {
        VStack(spacing: 10) {
            // Name the declarer — a first-time player deciding a game-winning
            // move needs to know whose kang this is and what tile it holds.
            Text(prompt.source == .addedKang
                 ? "\(SeatNames.name(for: prompt.by)) is upgrading to Kang — rob the \(prompt.discard.displayName)?"
                 : "Claim \(prompt.discard.displayName)?")
                .font(.headline)
                .foregroundStyle(.white)

            if let recommendation {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "graduationcap.fill")
                        .accessibilityHidden(true)
                    Text(CoachPhrases.reason(for: recommendation))
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            }

            HStack(spacing: 10) {
                ForEach(Array(prompt.claims.enumerated()), id: \.offset) { _, claim in
                    Button {
                        viewModel.respondToClaim(.claim(claim))
                    } label: {
                        claimLabel(label(for: claim), background: color(for: claim), isPick: recommended == .claim(claim))
                    }
                    .accessibilityLabel(label(for: claim))
                    .accessibilityHint(recommended == .claim(claim) ? "Coach recommends this move" : "")
                }
                Button {
                    viewModel.respondToClaim(.pass)
                } label: {
                    claimLabel("Pass", background: .gray.opacity(0.7), isPick: recommended == .pass)
                }
                .accessibilityLabel("Pass")
                .accessibilityHint(recommended == .pass ? "Coach recommends this move" : "")
            }
        }
        .padding(16)
        // This is a modal decision surface. Keep board labels and river tiles
        // from bleeding through its title and explanation late in a hand.
        .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 18))
        // Bottom inset comes from the call site, which knows the letterbox.
    }

    private func claimLabel(_ text: String, background: Color, isPick: Bool) -> some View {
        HStack(spacing: 6) {
            if isPick {
                Image(systemName: "graduationcap.fill")
                    .accessibilityHidden(true)
            }
            Text(text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
            .font(.subheadline.bold())
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(background, in: Capsule())
            .overlay(
                Capsule().stroke(
                    Color(red: 0.25, green: 0.85, blue: 0.8),
                    lineWidth: isPick ? 2.5 : 0
                )
            )
            .foregroundStyle(.white)
    }

    private func label(for claim: Claim) -> String {
        switch claim {
        case .win: "Win!"
        case .pung: "Pung"
        case .kang: "Kang"
        case .chow(let a, let b):
            // Show the whole resulting run in the shared compact form.
            "Chow \(Meld(kind: .chow, tiles: [a, b, prompt.discard], isExposed: true).displayName)"
        }
    }

    private func color(for claim: Claim) -> Color {
        switch claim {
        case .win: .red
        case .pung, .kang: .orange
        case .chow: .teal
        }
    }
}
