import SwiftUI

struct MainMenuView: View {
    @Bindable var viewModel: GameViewModel
    let onMultiplayer: (LobbyViewModel.Mode) -> Void
    @State private var showsHowToPlay = false
    @State private var showsAbout = false
    @State private var confirmsNewGame = false

    private let gold = Color(red: 0.95, green: 0.75, blue: 0.25)
    private let goldText = Color(red: 0.25, green: 0.15, blue: 0.02)
    private let teal = Color(red: 0.16, green: 0.55, blue: 0.52)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.25, blue: 0.18), Color(red: 0.04, green: 0.14, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // The full column is taller than an iPhone's landscape height once
            // every row is present (Resume + multiplayer + coach + options),
            // so let the layout degrade gracefully instead of hand-tuning one
            // size: the roomy variant where it fits (iPad), a tightened one
            // everywhere else.
            ViewThatFits(in: .vertical) {
                menu(compact: false)
                menu(compact: true)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button("About & Privacy") { showsAbout = true }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
                .padding(12)
                .contentShape(Rectangle())
        }
        .ignoresSafeArea(.keyboard)
        .fullScreenCover(isPresented: $showsHowToPlay) {
            HowToPlayView { showsHowToPlay = false }
        }
        .sheet(isPresented: $showsAbout) { AboutView() }
        .alert("Start a new game?", isPresented: $confirmsNewGame) {
            Button("New Game", role: .destructive) { viewModel.startNewGame() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your saved game and its scores will be replaced.")
        }
    }

    private func menu(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 14) {
            VStack(spacing: 4) {
                // Simple tile motif — the mahjong emoji doesn't render on
                // all simulator configurations.
                RoundedRectangle(cornerRadius: compact ? 6 : 8)
                    .fill(Color(red: 0.97, green: 0.95, blue: 0.89))
                    .frame(width: compact ? 32 : 40, height: compact ? 42 : 53)
                    .overlay(
                        Text("萬")
                            .font(.system(size: compact ? 22 : 28, weight: .semibold))
                            .foregroundStyle(Color(red: 0.72, green: 0.15, blue: 0.15))
                    )
                    .shadow(radius: 4, y: 2)
                Text("Pinoy Mahjong")
                    .font(.system(size: compact ? 26 : 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Filipino 16-tile mahjong · offline · play bots or friends nearby")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
            }

            VStack(spacing: compact ? 7 : 10) {
                // Resume (when a save exists) and New Game share one row so
                // the column fits a landscape iPhone with How to Play added.
                HStack(spacing: 8) {
                    if viewModel.hasSavedSession {
                        Button {
                            viewModel.resumeSavedSession()
                        } label: {
                            Text("Resume")
                                .font(.title3.bold())
                                .frame(width: 150)
                                .padding(.vertical, compact ? 8 : 11)
                                .background(gold, in: Capsule())
                                .foregroundStyle(goldText)
                        }
                    }
                    Button {
                        if viewModel.hasSavedSession {
                            confirmsNewGame = true
                        } else {
                            viewModel.startNewGame()
                        }
                    } label: {
                        Text("New Game")
                            .font(.title3.bold())
                            .frame(width: viewModel.hasSavedSession ? 150 : 220)
                            .padding(.vertical, compact ? 8 : 11)
                            .background(
                                viewModel.hasSavedSession ? AnyShapeStyle(.white.opacity(0.15)) : AnyShapeStyle(gold),
                                in: Capsule()
                            )
                            .foregroundStyle(viewModel.hasSavedSession ? Color.white : goldText)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        showsHowToPlay = true
                    } label: {
                        Label("How to Play", systemImage: "book")
                            .font(.subheadline.bold())
                            .frame(width: 140)
                            .padding(.vertical, compact ? 8 : 10)
                            .background(
                                HowToPlayProgress.hasStarted ? AnyShapeStyle(.white.opacity(0.15)) : AnyShapeStyle(teal),
                                in: Capsule()
                            )
                            .foregroundStyle(.white)
                    }
                    .accessibilityHint("Rules, lessons and a glossary for new players")
                    // Local multiplayer over Wi-Fi/Bluetooth: host a table or
                    // join a nearby one. Bots fill any empty seats.
                    Button {
                        onMultiplayer(.host)
                    } label: {
                        Label("Host", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.subheadline.bold())
                            .frame(width: 96)
                            .padding(.vertical, compact ? 8 : 10)
                            .background(.white.opacity(0.15), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Host a nearby table")
                    Button {
                        onMultiplayer(.join)
                    } label: {
                        Label("Join", systemImage: "person.2.wave.2")
                            .font(.subheadline.bold())
                            .frame(width: 96)
                            .padding(.vertical, compact ? 8 : 10)
                            .background(.white.opacity(0.15), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Join a nearby table")
                }

                // Your display name — what other players see at your seat in
                // multiplayer (blank falls back to the device name). Bound
                // straight to the persisted pref.
                HStack(spacing: 8) {
                    Text("Name")
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.62))
                    // A vertical Divider in an HStack takes all the height it
                    // is offered; pin it or the capsule balloons.
                    Divider()
                        .frame(height: 16)
                        .overlay(.white.opacity(0.2))
                    TextField(text: $viewModel.playerName) {
                        Text("Your name").foregroundStyle(.white.opacity(0.4))
                    }
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Player name")
                    .accessibilityHint("Shown to other players at nearby tables")
                }
                .frame(width: 220)
                .padding(.horizontal, 12)
                .padding(.vertical, compact ? 7 : 9)
                .background(.white.opacity(0.12), in: Capsule())

                // Beginner coach: Hints teach the principle, Full names the
                // move. Long-press to bring back the one-time tips.
                optionRow(
                    title: "Coach",
                    options: CoachMode.allCases.map { ($0.label, $0 == viewModel.coachMode) },
                    select: { viewModel.selectCoachMode(CoachMode.allCases[$0]) },
                    accent: teal
                )
                .contextMenu {
                    Button("Reset beginner tips") {
                        viewModel.resetCoachTips()
                    }
                }

                optionRow(
                    title: "Difficulty",
                    options: Difficulty.allCases.map { ($0.label, $0 == viewModel.difficulty) },
                    select: { viewModel.selectDifficulty(Difficulty.allCases[$0]) },
                    accent: gold
                )
                optionRow(
                    title: "Speed",
                    options: GameSpeed.allCases.map { ($0.label, $0 == viewModel.speed) },
                    select: { viewModel.selectSpeed(GameSpeed.allCases[$0]) },
                    accent: teal
                )
            }
        }
        .padding(.vertical, 10)
    }

    /// Three-segment mini-capsule picker matching the menu's capsule idiom.
    private func optionRow(
        title: String,
        options: [(label: String, selected: Bool)],
        select: @escaping (Int) -> Void,
        accent: Color
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 62, alignment: .trailing)
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button {
                    select(index)
                } label: {
                    // Checkmark + tint: the selected segment never relies on
                    // colour alone (NFR-16).
                    HStack(spacing: 3) {
                        if option.selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .accessibilityHidden(true)
                        }
                        Text(option.label)
                    }
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            option.selected ? AnyShapeStyle(accent) : AnyShapeStyle(.white.opacity(0.12)),
                            in: Capsule()
                        )
                        .foregroundStyle(option.selected ? .black : .white)
                }
                .accessibilityLabel("\(title): \(option.label)")
                .accessibilityAddTraits(option.selected ? [.isSelected] : [])
            }
        }
    }
}
