import SwiftUI
import MahjongCore

struct WinSheetView: View {
    let outcome: Outcome
    let viewModel: GameViewModel
    @State private var confirmHostQuit = false

    var body: some View {
        ScrollView {
        VStack(spacing: 16) {
            switch outcome {
            case .won(let seat, let score, let decomposition):
                Text(seat == viewModel.localSeat ? "You win! 🎉" : "\(SeatNames.shortName(for: seat)) wins")
                    .font(.largeTitle.bold())
                    .lineLimit(1)

                // The winning hand itself: five sets and a pair. Opponents'
                // hands stay face-down on the board, so this is where a
                // learner sees WHY it won.
                winningHand(decomposition)

                VStack(spacing: 6) {
                    ForEach(score.ambitions, id: \.self) { ambition in
                        scoreRow(ambition, markers: viewModel.rules.ambitionMarkers[ambition] ?? 0)
                    }
                    Divider()
                    row("Markers", "\(score.markers)")
                        .font(.title3.bold())
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 560)

            case .drawn:
                Text("Draw")
                    .font(.largeTitle.bold())
                Text("The wall ran out with no winner. Nobody scores.")
                    .foregroundStyle(.secondary)
            }

            if let nextDealer {
                Text(nextDealer)
                    .font(.footnote)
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

            // The table closed while this sheet was up (the host usually
            // ends the game from here), so there is no next hand to wait for.
            if let reason = viewModel.multiplayerEnded {
                Text("Game over. \(reason)")
                    .font(.subheadline.bold())
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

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
                if viewModel.isPeer, viewModel.multiplayerEnded == nil {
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
                } else if !viewModel.isPeer {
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
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        }
        .presentationDetents([.large])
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

    /// "Dealer stays: Marlon deals again" / "The deal passes to Nena" —
    /// straight from the engine's rotation policy, so it can't drift.
    private var nextDealer: String? {
        guard let state = viewModel.state else { return nil }
        let next = HandRotation.next(after: outcome, dealer: state.dealer, dealPasses: 0)
        if next.dealer == state.dealer {
            let who = SeatNames.name(for: state.dealer)
            return who == "You" ? "You keep the deal for the next hand." : "\(who) keeps the deal for the next hand."
        }
        let who = SeatNames.name(for: next.dealer)
        return who == "You" ? "The deal passes to you." : "The deal passes to \(who)."
    }

    private func winningHand(_ decomposition: WinDecomposition) -> some View {
        ViewThatFits(in: .horizontal) {
            handRow(decomposition, width: 24)
            handRow(decomposition, width: 19)
            handRow(decomposition, width: 15)
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Winning hand")
    }

    private func handRow(_ decomposition: WinDecomposition, width: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: width * 0.4) {
            ForEach(Array(decomposition.sets.enumerated()), id: \.offset) { _, meld in
                VStack(spacing: 2) {
                    TileGroupView(tiles: meld.tiles, label: setLabel(meld), width: width)
                    Text(setCaption(meld))
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            VStack(spacing: 2) {
                TileGroupView(tiles: decomposition.pair, label: "Pair of \(decomposition.pair.first?.displayName ?? "")", width: width)
                Text("Pair")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize()
    }

    private func setCaption(_ meld: Meld) -> String {
        let kind = switch meld.kind {
        case .chow: "Chow"
        case .pung: "Pung"
        case .kang: "Kang"
        }
        return meld.isExposed ? "\(kind)\nclaimed" : kind
    }

    private func setLabel(_ meld: Meld) -> String {
        let kind = switch meld.kind {
        case .chow: "Chow"
        case .pung: "Pung"
        case .kang: "Kang"
        }
        return "\(kind) of \(meld.displayName)\(meld.isExposed ? ", claimed" : ", concealed")"
    }

    private func scoreRow(_ ambition: Ambition, markers: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(ambitionName(ambition))
                Text(CoachPhrases.explanation(for: ambition))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("+\(markers)")
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }

    private func ambitionName(_ ambition: Ambition) -> String {
        switch ambition {
        case .bunot: "Búnot (self-draw)"
        case .todas: "Tódas (off a discard)"
        case .robbedKang: "Robbed Kang"
        case .allChow: "All Chow"
        case .allPung: "All Pung"
        case .allUp: "All Up (concealed)"
        case .escalera: "Escalera"
        case .noFlower: "No Flower"
        }
    }
}
