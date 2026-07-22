import SwiftUI
import SpriteKit
import MahjongCore
import MahjongAI

struct GameContainerView: View {
    @Bindable var viewModel: GameViewModel
    @State private var scene = GameScene(size: CGSize(width: 852, height: 393))
    @State private var showsDiscardLog = false
    @State private var confirmHostQuit = false

    var body: some View {
        GeometryReader { proxy in
            // Full-screen board: the scene resizes to the view and scales its
            // elements with screen size (down on small phones, up on iPad).
            // Must mirror GameScene.bs exactly so the chrome tracks the tiles.
            let boardScale = min(min(proxy.size.width / 880, proxy.size.height / 400), 1.6)

            ZStack {
                SpriteView(scene: scene)
                    .ignoresSafeArea()
                    .onAppear {
                        scene.size = proxy.size
                        scene.localSeat = viewModel.localSeat
                        scene.onTileTapped = { tile in
                            viewModel.tileTapped(tile)
                        }
                        viewModel.renderer = scene
                        viewModel.syncRenderer()
                        viewModel.beginPlayIfReady()
                    }

                overlayChrome(boardScale: boardScale)
            }
        }
        .background(Color(red: 0.09, green: 0.30, blue: 0.22).ignoresSafeArea())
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
        // Quitting as host ends the table for everyone — confirm first.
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
        // The host vanished (quit, crash, backgrounded) — nothing to play on.
        .alert(
            "Game over",
            isPresented: multiplayerEndedBinding,
            actions: {
                Button("OK") {
                    viewModel.quitToMenu()
                }
            },
            message: {
                Text(viewModel.multiplayerEnded ?? "")
            }
        )
    }

    private func overlayChrome(boardScale: CGFloat) -> some View {
        VStack {
            HStack {
                Button {
                    if viewModel.isHost {
                        confirmHostQuit = true
                    } else {
                        viewModel.quitToMenu()
                    }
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

                // Animation speed — cycles Slow → Normal → Fast, mid-game OK.
                Button {
                    viewModel.cycleSpeed()
                } label: {
                    Label(viewModel.speed.label, systemImage: viewModel.speed.icon)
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
                        Text("\(SeatNames.shortName(for: seat)) \(viewModel.markers[seat.rawValue])")
                            .font(.caption2.bold().monospacedDigit())
                            .lineLimit(1)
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
                } else if let name = viewModel.waitingOnName {
                    Text("Waiting for \(name)…")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white.opacity(0.85))
                } else {
                    // Keeps the tally centered when the turn chip is absent.
                    Color.clear.frame(width: 70, height: 1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if let notice = viewModel.disconnectNotice {
                Text(notice)
                    .font(.footnote.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.orange.opacity(0.92), in: Capsule())
                    .foregroundStyle(.black)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let notice = viewModel.claimLostNotice {
                Text(notice)
                    .font(.footnote.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.orange.opacity(0.92), in: Capsule())
                    .foregroundStyle(.black)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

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

            // The coach panel sits ABOVE the bottom controls in the layout
            // flow, so it can never cover the Win/Kang/Discard buttons it's
            // advising about — no overlap regardless of button count or screen
            // size. The Spacer above absorbs its height, so showing/hiding the
            // coach never shifts the action bar.
            if viewModel.coachEnabled, let advice = viewModel.coachAdvice {
                HStack {
                    CoachView(advice: advice, tip: viewModel.coachTip)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.bottom, 8)
            }

            if let prompt = viewModel.claimPrompt {
                ClaimPromptView(prompt: prompt, viewModel: viewModel)
                    .padding(.bottom, 108 * boardScale)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if viewModel.isHumanTurn {
                humanActionBar(boardScale: boardScale)
            }
        }
        .animation(.spring(duration: 0.3), value: viewModel.claimPrompt?.id)
        .animation(.spring(duration: 0.25), value: showsDiscardLog)
        .animation(.spring(duration: 0.25), value: viewModel.claimLostNotice)
        .animation(.spring(duration: 0.25), value: viewModel.disconnectNotice)
        .animation(.spring(duration: 0.25), value: viewModel.coachAdvice)
    }

    private func humanActionBar(boardScale: CGFloat) -> some View {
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
                    Text(kangButtonLabel(for: tile))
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
        // Board-relative: keep clear of the right seat's meld column and float
        // the bar the same height above the (scaled) hand on every screen.
        .padding(.trailing, 96 * boardScale)
        .padding(.bottom, 112 * boardScale)
    }

    /// A kang that promotes an existing exposed pung (you punged holding the
    /// fourth copy) reads as an upgrade — testers took the plain "Kang" label
    /// for a bug ("I already punged this").
    private func kangButtonLabel(for tile: Tile) -> String {
        let promotesPung = viewModel.state?[viewModel.localSeat].melds
            .contains { $0.kind == .pung && $0.tiles.first == tile } ?? false
        return promotesPung ? "Upgrade to Kang \(tile.displayName)" : "Kang \(tile.displayName)"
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

    private var multiplayerEndedBinding: Binding<Bool> {
        Binding(
            get: { viewModel.multiplayerEnded != nil },
            set: { _ in }
        )
    }
}
