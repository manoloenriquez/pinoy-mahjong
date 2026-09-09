import SwiftUI
import MahjongCore

struct WinSheetView: View {
    let outcome: Outcome
    let viewModel: GameViewModel
    @State private var confirmHostQuit = false

    var body: some View {
        VStack(spacing: 18) {
            switch outcome {
            case .won(let seat, let score, _):
                Text(seat == viewModel.localSeat ? "You win! 🎉" : "\(SeatNames.shortName(for: seat)) wins")
                    .font(.largeTitle.bold())
                    .lineLimit(1)

                VStack(spacing: 8) {
                    row("Win type", winTypeLabel(score.winType))
                    ForEach(score.ambitions.filter { $0 != .bunot && $0 != .todas }, id: \.self) { ambition in
                        row("Ambition", ambitionName(ambition))
                    }
                    Divider()
                    row("Markers", "\(score.markers)")
                        .font(.title3.bold())
                }
                .padding(.horizontal, 24)

            case .drawn:
                Text("Draw")
                    .font(.largeTitle.bold())
                Text("The wall ran out with no winner.")
                    .foregroundStyle(.secondary)
            }

            // Session scoreboard across hands.
            HStack(spacing: 18) {
                ForEach(Seat.allCases, id: \.self) { seat in
                    VStack(spacing: 2) {
                        Text(SeatNames.shortName(for: seat))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("\(viewModel.markers[seat.rawValue])")
                            .font(.headline.monospacedDigit())
                    }
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 20)
            .background(.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 12) {
                Button {
                    // The host's exit ends the table for everyone — confirm
                    // here exactly as the in-game Menu button does (FR-MP-10).
                    if viewModel.isHost {
                        confirmHostQuit = true
                    } else {
                        viewModel.quitToMenu()
                    }
                } label: {
                    Text(viewModel.isHost ? "End Game" : "Menu")
                        .frame(width: 110)
                        .padding(.vertical, 12)
                        .background(.gray.opacity(0.25), in: Capsule())
                }
                if viewModel.isPeer {
                    // Only the host deals the next hand; this sheet dismisses
                    // itself when the `.nextHand` message lands.
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("Waiting for host…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 160)
                    .padding(.vertical, 12)
                } else {
                    Button {
                        viewModel.startNextHand()
                    } label: {
                        Text("Next Hand")
                            .bold()
                            .frame(width: 140)
                            .padding(.vertical, 12)
                            .background(Color(red: 0.95, green: 0.75, blue: 0.25), in: Capsule())
                            .foregroundStyle(.black)
                    }
                }
            }
            .padding(.top, 6)
        }
        .padding(.vertical, 28)
        .presentationDetents([.medium])
        // "Keep Playing" only dismisses the dialog; the result sheet stays up
        // until the host deals the next hand.
        .confirmationDialog(
            "End the game for everyone at the table?",
            isPresented: $confirmHostQuit,
            titleVisibility: .visible
        ) {
            Button("End Game", role: .destructive) {
                viewModel.quitToMenu()
            }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }

    private func winTypeLabel(_ winType: WinType) -> String {
        switch winType {
        case .bunot: "Búnot (self-draw)"
        case .todas: "Tódas (off a discard)"
        case .robbedKang: "Robbed Kang (stolen upgrade)"
        }
    }

    private func ambitionName(_ ambition: Ambition) -> String {
        switch ambition {
        case .bunot: "Búnot"
        case .todas: "Tódas"
        case .robbedKang: "Robbed Kang"
        case .allChow: "All Chow"
        case .allPung: "All Pung"
        case .allUp: "All Up (concealed)"
        case .escalera: "Escalera"
        case .noFlower: "No Flower"
        }
    }
}
