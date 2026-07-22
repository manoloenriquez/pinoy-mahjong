import SwiftUI
import MahjongCore

/// Bottom overlay listing only the legal claims (plus Pass). No timer in v1 —
/// the game waits for the tap.
struct ClaimPromptView: View {
    let prompt: GameViewModel.ClaimPrompt
    let viewModel: GameViewModel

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
                        Text(label(for: claim))
                            .font(.subheadline.bold())
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(color(for: claim), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                Button {
                    viewModel.respondToClaim(.pass)
                } label: {
                    Text("Pass")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(.gray.opacity(0.7), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(16)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        // Bottom inset comes from the call site, which knows the letterbox.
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
