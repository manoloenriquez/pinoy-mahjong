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

    var body: some View {
        VStack(spacing: 10) {
            Text("Claim \(prompt.discard.displayName)?")
                .font(.headline)
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                ForEach(Array(prompt.claims.enumerated()), id: \.offset) { _, claim in
                    Button {
                        viewModel.respondToClaim(.claim(claim))
                    } label: {
                        claimLabel(label(for: claim), background: color(for: claim), isPick: recommended == .claim(claim))
                    }
                }
                Button {
                    viewModel.respondToClaim(.pass)
                } label: {
                    claimLabel("Pass", background: .gray.opacity(0.7), isPick: recommended == .pass)
                }
            }
        }
        .padding(16)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        // Bottom inset comes from the call site, which knows the letterbox.
    }

    private func claimLabel(_ text: String, background: Color, isPick: Bool) -> some View {
        Text(isPick ? "🎓 \(text)" : text)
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
