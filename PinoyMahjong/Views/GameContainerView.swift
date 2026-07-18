import SwiftUI
import SpriteKit
import MahjongCore

struct GameContainerView: View {
    @Bindable var viewModel: GameViewModel
    @State private var scene = GameScene(size: CGSize(width: 852, height: 393))
    @State private var showsDiscardLog = false

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                SpriteView(scene: scene)
                    .ignoresSafeArea()
                    .onAppear {
                        scene.size = proxy.size
                        scene.scaleMode = .resizeFill
                        scene.onTileTapped = { tile in
                            viewModel.tileTapped(tile)
                        }
                        viewModel.renderer = scene
                        viewModel.syncRenderer()
                        viewModel.beginPlayIfReady()
                    }
            }
            .ignoresSafeArea()

            overlayChrome
        }
        .sensoryFeedback(.impact(weight: .light), trigger: viewModel.discardHaptic)
        .sensoryFeedback(.impact(weight: .medium), trigger: viewModel.claimHaptic)
        .sensoryFeedback(.success, trigger: viewModel.winHaptic)
        .onChange(of: viewModel.drawTick) { SoundPlayer.shared.play(.draw) }
        .onChange(of: viewModel.discardHaptic) { SoundPlayer.shared.play(.discard) }
        .onChange(of: viewModel.claimHaptic) { SoundPlayer.shared.play(.claim) }
        .onChange(of: viewModel.winHaptic) { SoundPlayer.shared.play(.win) }
        .sheet(item: outcomeBinding) { boxed in
            WinSheetView(outcome: boxed.outcome, viewModel: viewModel)
                .interactiveDismissDisabled()
        }
    }

    private var overlayChrome: some View {
        VStack {
            HStack {
                Button {
                    viewModel.quitToMenu()
                } label: {
                    Label("Menu", systemImage: "line.3.horizontal")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }

                // Hand sort control — the active mode is always visible.
                Button {
                    viewModel.cycleSortMode()
                } label: {
                    Label("Sort: \(viewModel.sortMode.label)", systemImage: "arrow.up.arrow.down")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }

                Spacer()

                // Running session tally.
                HStack(spacing: 10) {
                    ForEach(Seat.allCases, id: \.self) { seat in
                        Text("\(SeatNames.name(for: seat)) \(viewModel.markers[seat.rawValue])")
                            .font(.caption2.bold().monospacedDigit())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.black.opacity(0.35), in: Capsule())
                .foregroundStyle(.white.opacity(0.9))

                Spacer()

                Button {
                    showsDiscardLog.toggle()
                } label: {
                    Label("Log", systemImage: "list.bullet.rectangle")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(showsDiscardLog ? .white.opacity(0.25) : .black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }

                if viewModel.isHumanTurn {
                    Text("Your turn")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.yellow.opacity(0.85), in: Capsule())
                        .foregroundStyle(.black)
                } else {
                    // Keeps the tally centered when the turn chip is absent.
                    Color.clear.frame(width: 70, height: 1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if showsDiscardLog {
                HStack {
                    Spacer()
                    DiscardLogView(entries: viewModel.discardLogEntries) {
                        showsDiscardLog = false
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            Spacer()

            if let prompt = viewModel.claimPrompt {
                ClaimPromptView(prompt: prompt, viewModel: viewModel)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if viewModel.isHumanTurn {
                humanActionBar
            }
        }
        .animation(.spring(duration: 0.3), value: viewModel.claimPrompt?.id)
        .animation(.spring(duration: 0.25), value: showsDiscardLog)
    }

    private var humanActionBar: some View {
        HStack(spacing: 10) {
            if viewModel.humanCanDeclareWin {
                Button {
                    viewModel.declareWin()
                } label: {
                    Text("Win!")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(.red, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            ForEach(viewModel.humanKangOptions, id: \.self) { tile in
                Button {
                    viewModel.declareKang(tile)
                } label: {
                    Text("Kang \(tile.displayName)")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.orange, in: Capsule())
                        .foregroundStyle(.black)
                }
            }
            Spacer()
            Button {
                viewModel.confirmDiscard()
            } label: {
                Text("Discard")
                    .font(.headline)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(
                        viewModel.selectedTile == nil ? Color.gray.opacity(0.5) : Color(red: 0.95, green: 0.75, blue: 0.25),
                        in: Capsule()
                    )
                    .foregroundStyle(.black)
            }
            .disabled(viewModel.selectedTile == nil)
        }
        .padding(.leading, 20)
        .padding(.trailing, 96) // keep clear of the right seat's meld column
        .padding(.bottom, 112)
    }

    /// `Outcome` isn't Identifiable; box it for `.sheet(item:)`.
    private struct OutcomeBox: Identifiable {
        let id = 0
        let outcome: Outcome
    }

    private var outcomeBinding: Binding<OutcomeBox?> {
        Binding(
            get: { viewModel.outcome.map { OutcomeBox(outcome: $0) } },
            set: { _ in }
        )
    }
}
