import SwiftUI
import SpriteKit
import MahjongCore
import MahjongAI

struct GameContainerView: View {
    private struct BoardViewport: Equatable {
        var size: CGSize
        var top: CGFloat
        var left: CGFloat
        var bottom: CGFloat
        var right: CGFloat
    }

    @Bindable var viewModel: GameViewModel
    @State private var scene = GameScene(size: CGSize(width: 852, height: 393))
    @State private var boardDrawn = false
    @State private var showsDiscardLog = false
    @State private var confirmHostQuit = false
    @State private var showsHowToPlay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Overlay entrances slide in, or simply fade under Reduce Motion.
    private func slide(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { proxy in
            // The board draws edge to edge, but `proxy.size` is only the
            // safe area. Handing that to the scene made SpriteKit stretch
            // the whole table to fill the rest of the screen.
            let insets = proxy.safeAreaInsets
            let fullSize = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            let layout = BoardLayout(size: fullSize, insets: UIEdgeInsets(
                top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing
            ))
            let viewport = BoardViewport(
                size: fullSize,
                top: proxy.safeAreaInsets.top,
                left: proxy.safeAreaInsets.leading,
                bottom: proxy.safeAreaInsets.bottom,
                right: proxy.safeAreaInsets.trailing
            )

            ZStack {
                SpriteView(scene: scene)
                    .ignoresSafeArea()
                    // BoardAccessibilityOverlay describes the board instead.
                    .accessibilityHidden(true)
                    .onAppear {
                        scene.onFirstFrames = { boardDrawn = true }
                        scene.updateViewport(
                            size: viewport.size,
                            top: viewport.top,
                            left: viewport.left,
                            bottom: viewport.bottom,
                            right: viewport.right
                        )
                        scene.localSeat = viewModel.localSeat
                        // The scene reports the tapped SLOT (position identity,
                        // not just tile value) — keep the name honest so the
                        // Tile-taking overload can't silently bind here.
                        scene.onTileTapped = { slot in
                            viewModel.tileTapped(slot)
                        }
                        viewModel.attachRenderer(scene)
                    }

                // SpriteKit shows a plain grey view until it has drawn, which
                // flashed every time a table opened.
                if !boardDrawn {
                    Color(red: 0.09, green: 0.30, blue: 0.22)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                // VoiceOver's view of the pixel board; touch passes through.
                BoardAccessibilityOverlay(viewModel: viewModel)
                    .allowsHitTesting(false)

                overlayChrome(layout: layout, viewportHeight: proxy.size.height)

                if showsHowToPlay {
                    HowToPlayView { showsHowToPlay = false }
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .zIndex(20)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showsHowToPlay)
            .onChange(of: viewport) { _, viewport in
                scene.updateViewport(
                    size: viewport.size,
                    top: viewport.top,
                    left: viewport.left,
                    bottom: viewport.bottom,
                    right: viewport.right
                )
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

    private func overlayChrome(layout: BoardLayout, viewportHeight: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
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
                .fixedSize()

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
                .fixedSize()
                .accessibilityLabel("Sort hand")
                .accessibilityValue(viewModel.sortMode.label)

                // Animation speed — cycles Slow → Normal → Fast, mid-game OK.
                Button {
                    viewModel.cycleSpeed()
                } label: {
                    // Icon only: the scores beside it need the room.
                    Label(viewModel.speed.label, systemImage: viewModel.speed.icon)
                        .labelStyle(.iconOnly)
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                .fixedSize()
                .accessibilityLabel("Game speed")
                .accessibilityValue(viewModel.speed.label)

                // Help: the rules course, and the coach level (solo only —
                // the coach sits out multiplayer). Never leaves the table.
                Menu {
                    Button {
                        showsHowToPlay = true
                    } label: {
                        Label("How to Play", systemImage: "book")
                    }
                    if !viewModel.isMultiplayer {
                        Picker("Coach", selection: Binding(
                            get: { viewModel.coachMode },
                            set: { viewModel.selectCoachMode($0) }
                        )) {
                            ForEach(CoachMode.allCases, id: \.self) { mode in
                                Text("Coach: \(mode.label)").tag(mode)
                            }
                        }
                    }
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                        .font(.footnote.bold())
                        .labelStyle(.iconOnly)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Help and coach")
                .fixedSize()

                Spacer(minLength: 0)

                // Running session tally.
                HStack(spacing: 10) {
                    ForEach(Seat.allCases, id: \.self) { seat in
                        // A long name may shorten; the score never does.
                        HStack(spacing: 3) {
                            Text(SeatNames.name(for: seat))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text("\(viewModel.markers[seat.rawValue])")
                                .monospacedDigit()
                                .fixedSize()
                        }
                        .font(.caption2.bold())
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.black.opacity(0.35), in: Capsule())
                .foregroundStyle(.white.opacity(0.9))
                .layoutPriority(1)

                Spacer(minLength: 0)

                Button {
                    showsDiscardLog.toggle()
                } label: {
                    // Open state is carried by the filled icon as well as the
                    // tint, so it never depends on colour alone (NFR-16).
                    Label("Log", systemImage: showsDiscardLog ? "list.bullet.rectangle.fill" : "list.bullet.rectangle")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(showsDiscardLog ? .white.opacity(0.25) : .black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                .fixedSize()
                .accessibilityLabel("Discard log")
                .accessibilityValue(showsDiscardLog ? "Open" : "Closed")

                if viewModel.isHumanTurn {
                    Text("Your turn")
                        .fixedSize()
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.yellow.opacity(0.85), in: Capsule())
                        .foregroundStyle(.black)
                } else if let name = viewModel.waitingOnName {
                    // The names beside the scores come first; this shortens
                    // to fit what is left (the turn ring shows who too).
                    ViewThatFits(in: .horizontal) {
                        Text("Waiting for \(name)…").fixedSize()
                        Label(name, systemImage: "hourglass").fixedSize()
                        Image(systemName: "hourglass")
                    }
                    .font(.footnote.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.35), in: Capsule())
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Waiting for \(name)")
                } else {
                    // Keeps the tally centered when the turn chip is absent.
                    Text("Your turn")
                        .fixedSize()
                        .font(.footnote.bold())
                        .padding(.horizontal, 12)
                        .hidden()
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
                    .transition(slide(.top))
            }

            if let notice = viewModel.claimLostNotice {
                Text(notice)
                    .font(.footnote.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.orange.opacity(0.92), in: Capsule())
                    .foregroundStyle(.black)
                    .padding(.top, 6)
                    .transition(slide(.top))
            }

            Spacer()

            // The coach panel sits ABOVE the bottom controls in the layout
            // flow, so it can never cover the Win/Kang/Discard buttons it's
            // advising about — no overlap regardless of button count or screen
            // size. The Spacer above absorbs its height, so showing/hiding the
            // coach never shifts the action bar.
            // ClaimPromptView carries the recommendation and its explanation
            // inline. Hiding the full coach card here avoids stacking two large
            // overlays over the board for the same decision.
            if viewModel.coachEnabled, viewModel.claimPrompt == nil, let advice = viewModel.coachAdvice {
                HStack {
                    CoachView(
                        advice: advice,
                        tip: viewModel.coachTip,
                        showsPick: viewModel.coachShowsPick,
                        onReveal: { viewModel.revealCoachPick() },
                        onTipShown: { viewModel.coachTipShown() }
                    )
                    .transition(slide(.leading))
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.bottom, 8)
            }

            if let prompt = viewModel.claimPrompt {
                ClaimPromptView(prompt: prompt, viewModel: viewModel)
                    .padding(.bottom, layout.actionBarBottomPadding)
                    .transition(slide(.bottom))
            } else if viewModel.isHumanTurn {
                humanActionBar(layout: layout)
            }
          }

          // Independent overlay: opening the log no longer consumes the
          // VStack's flexible height and collapses when Coach is also visible.
          if showsDiscardLog {
              DiscardLogView(entries: viewModel.discardLogEntries) {
                  showsDiscardLog = false
              }
              .frame(height: min(250, max(150, viewportHeight * 0.46)))
              .padding(.trailing, 16)
              .padding(.top, 50)
              .transition(slide(.trailing))
              .zIndex(10)
          }
        }
        .animation(.spring(duration: 0.3), value: viewModel.claimPrompt?.id)
        .animation(.spring(duration: 0.25), value: showsDiscardLog)
        .animation(.spring(duration: 0.25), value: viewModel.claimLostNotice)
        .animation(.spring(duration: 0.25), value: viewModel.disconnectNotice)
        .animation(.spring(duration: 0.25), value: viewModel.coachAdvice)
    }

    private func humanActionBar(layout: BoardLayout) -> some View {
        HStack(spacing: 10) {
            Spacer()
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
        // BoardLayout reserves this line: above the hand, below the right
        // seat's river, left of the player's own exposed sets.
        .padding(.trailing, layout.actionBarTrailingPadding)
        .padding(.bottom, layout.actionBarBottomPadding)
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
            get: { viewModel.showsResultSheet ? viewModel.outcome.map { OutcomeBox(outcome: $0) } : nil },
            set: { _ in }
        )
    }

    private var multiplayerEndedBinding: Binding<Bool> {
        Binding(
            get: { viewModel.showsEndedAlert },
            set: { _ in }
        )
    }
}
