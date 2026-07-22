import SwiftUI

struct MainMenuView: View {
    let viewModel: GameViewModel

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.25, blue: 0.18), Color(red: 0.04, green: 0.14, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Compact enough for iPhone landscape (~400 pt tall) with both
            // option rows visible.
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    // Simple tile motif — the mahjong emoji doesn't render on
                    // all simulator configurations.
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(red: 0.97, green: 0.95, blue: 0.89))
                        .frame(width: 40, height: 53)
                        .overlay(
                            Text("萬")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(Color(red: 0.72, green: 0.15, blue: 0.15))
                        )
                        .shadow(radius: 4, y: 2)
                    Text("Pinoy Mahjong")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("16 tiles · 5 sets + a pair · you vs three bots")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                }

                VStack(spacing: 10) {
                    if viewModel.hasSavedSession {
                        Button {
                            viewModel.resumeSavedSession()
                        } label: {
                            Text("Resume")
                                .font(.title3.bold())
                                .frame(width: 220)
                                .padding(.vertical, 11)
                                .background(Color(red: 0.95, green: 0.75, blue: 0.25), in: Capsule())
                                .foregroundStyle(Color(red: 0.25, green: 0.15, blue: 0.02))
                        }
                    }
                    Button {
                        viewModel.startNewGame()
                    } label: {
                        Text("New Game")
                            .font(.title3.bold())
                            .frame(width: 220)
                            .padding(.vertical, 11)
                            .background(
                                viewModel.hasSavedSession ? AnyShapeStyle(.white.opacity(0.15)) : AnyShapeStyle(Color(red: 0.95, green: 0.75, blue: 0.25)),
                                in: Capsule()
                            )
                            .foregroundStyle(viewModel.hasSavedSession ? Color.white : Color(red: 0.25, green: 0.15, blue: 0.02))
                    }

                    // Beginner mode: the coach recommends moves and explains
                    // the game as you play.
                    Button {
                        viewModel.toggleCoach()
                    } label: {
                        Text(viewModel.coachEnabled ? "🎓 Coach: On" : "Coach: Off")
                            .font(.subheadline.bold())
                            .frame(width: 220)
                            .padding(.vertical, 10)
                            .background(
                                viewModel.coachEnabled
                                    ? AnyShapeStyle(Color(red: 0.16, green: 0.55, blue: 0.52))
                                    : AnyShapeStyle(.white.opacity(0.15)),
                                in: Capsule()
                            )
                            .foregroundStyle(.white)
                    }
                    Text("New to mahjong? Turn the coach on.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))

                    optionRow(
                        title: "Difficulty",
                        options: Difficulty.allCases.map { ($0.label, $0 == viewModel.difficulty) },
                        select: { viewModel.selectDifficulty(Difficulty.allCases[$0]) },
                        accent: Color(red: 0.95, green: 0.75, blue: 0.25)
                    )
                    optionRow(
                        title: "Speed",
                        options: GameSpeed.allCases.map { ($0.label, $0 == viewModel.speed) },
                        select: { viewModel.selectSpeed(GameSpeed.allCases[$0]) },
                        accent: Color(red: 0.16, green: 0.55, blue: 0.52)
                    )
                }
            }
        }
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
                    Text(option.label)
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            option.selected ? AnyShapeStyle(accent) : AnyShapeStyle(.white.opacity(0.12)),
                            in: Capsule()
                        )
                        .foregroundStyle(option.selected ? .black : .white)
                }
            }
        }
    }
}
