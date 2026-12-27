import SwiftUI
import MahjongCore

/// The in-app rules reference and beginner course. Content mirrors
/// docs/GAME_RULES.md (the canonical rules) — change both together. Lessons
/// are short, illustrated with real tile art, and remember which ones the
/// player has opened (UserDefaults, display-only).
struct HowToPlayView: View {
    /// Presented either as a cover (menu) or as an overlay layer in game, so
    /// the hand-result sheet can still present over it; the host closes it.
    let onClose: () -> Void
    @State private var selection: String = HowToPlayContent.lessons[0].id
    @State private var seen: Set<String> = HowToPlayProgress.seen

    private var lesson: HowToPlayContent.Lesson {
        HowToPlayContent.lessons.first { $0.id == selection } ?? HowToPlayContent.lessons[0]
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 210)
                .background(Color.black.opacity(0.25))
            Divider().overlay(.white.opacity(0.15))
            detail
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.25, blue: 0.18), Color(red: 0.04, green: 0.14, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .accessibilityAddTraits(.isModal)
        .onAppear { markSeen(selection) }
        .onChange(of: selection) { _, id in markSeen(id) }
    }

    private func markSeen(_ id: String) {
        seen.insert(id)
        HowToPlayProgress.seen = seen
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("How to Play")
                    .font(.headline)
                Spacer()
                Text("\(seen.intersection(HowToPlayContent.lessons.map(\.id)).count)/\(HowToPlayContent.lessons.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .accessibilityLabel("\(seen.count) of \(HowToPlayContent.lessons.count) lessons read")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(HowToPlayContent.lessons) { item in
                        Button {
                            selection = item.id
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .frame(width: 18)
                                    .accessibilityHidden(true)
                                Text(item.title)
                                    .font(.subheadline.weight(item.id == selection ? .bold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Spacer(minLength: 0)
                                if seen.contains(item.id) {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white.opacity(0.5))
                                        .accessibilityLabel("Read")
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                item.id == selection ? Color.white.opacity(0.16) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item.id == selection ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 6)
            }
        }
    }

    private var detail: some View {
        VStack(spacing: 0) {
            HStack {
                Text(lesson.title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    onClose()
                } label: {
                    Label("Done", systemImage: "xmark")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .accessibilityLabel("Close How to Play")
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(lesson.blocks.enumerated()), id: \.offset) { _, block in
                        blockView(block)
                    }
                    nextButton
                        .padding(.top, 6)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: 640, alignment: .leading)
            }
            .id(lesson.id) // scroll back to the top on every lesson change
        }
    }

    @ViewBuilder
    private var nextButton: some View {
        let lessons = HowToPlayContent.lessons
        if let index = lessons.firstIndex(where: { $0.id == selection }), index + 1 < lessons.count {
            Button {
                selection = lessons[index + 1].id
            } label: {
                Label("Next: \(lessons[index + 1].title)", systemImage: "arrow.right")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color(red: 0.95, green: 0.75, blue: 0.25), in: Capsule())
                    .foregroundStyle(Color(red: 0.25, green: 0.15, blue: 0.02))
            }
        } else {
            Button {
                onClose()
            } label: {
                Label("Ready to play", systemImage: "checkmark")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color(red: 0.95, green: 0.75, blue: 0.25), in: Capsule())
                    .foregroundStyle(Color(red: 0.25, green: 0.15, blue: 0.02))
            }
        }
    }

    private func tileGroups(_ groups: [HowToPlayContent.TileGroup], width: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: width * 0.45) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                VStack(spacing: 3) {
                    TileGroupView(tiles: Tile.tiles(group.notation), label: group.label, width: width)
                    Text(group.label)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                        .accessibilityHidden(true)
                }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func blockView(_ block: HowToPlayContent.Block) -> some View {
        switch block {
        case .text(let text):
            Text(text)
                .font(.body)
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

        case .bullets(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        Text(item)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(.callout)
            .foregroundStyle(.white.opacity(0.88))

        case .tiles(let groups, let caption):
            VStack(alignment: .leading, spacing: 6) {
                // A full 17-tile hand is wider than a small phone.
                ViewThatFits(in: .horizontal) {
                    ForEach([30, 26, 22, 18] as [CGFloat], id: \.self) { width in
                        tileGroups(groups, width: width)
                    }
                }
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .padding(12)
            .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))

        case .flower(let text):
            HStack(spacing: 12) {
                TileImage(tile: .bonus(0), width: 30)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))

        case .terms(let rows):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.term)
                            .font(.callout.bold())
                        Text(row.meaning)
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Which lessons the player has opened. Display-only progress.
enum HowToPlayProgress {
    private static let key = "howToPlaySeen"

    static var seen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: key) }
    }

    static var hasStarted: Bool { !seen.isEmpty }
}

/// The lesson text. Tile examples use the engine's notation ("4B 5B 6B") so
/// they always render as real tiles.
enum HowToPlayContent {
    struct TileGroup {
        let notation: String
        let label: String
    }

    enum Block {
        case text(String)
        case bullets([String])
        case tiles([TileGroup], caption: String?)
        case flower(String)
        case terms([(term: String, meaning: String)])
    }

    struct Lesson: Identifiable {
        let id: String
        let title: String
        let icon: String
        let blocks: [Block]
    }

    static let lessons: [Lesson] = [
        Lesson(id: "goal", title: "The goal", icon: "flag.checkered", blocks: [
            .text("Pinoy Mahjong is played by four players. Each of you holds 16 tiles. On your turn you draw a tile and throw one away, slowly improving your hand."),
            .text("You win by being first to complete a hand of five sets plus one pair — 17 tiles in all."),
            .tiles([
                TileGroup(notation: "1D 2D 3D", label: "Set"),
                TileGroup(notation: "4B 5B 6B", label: "Set"),
                TileGroup(notation: "7C 7C 7C", label: "Set"),
                TileGroup(notation: "2B 3B 4B", label: "Set"),
                TileGroup(notation: "9D 9D 9D", label: "Set"),
                TileGroup(notation: "5C 5C", label: "Pair"),
            ], caption: "A complete winning hand: five sets and a pair."),
            .text("Turn on the Coach (Hints or Full) from the menu and it will guide you through your first games."),
        ]),
        Lesson(id: "tiles", title: "The tiles", icon: "square.grid.3x3", blocks: [
            .text("There are three suits, numbered 1 to 9, with four copies of every tile:"),
            .tiles([TileGroup(notation: "1D 2D 3D 4D 5D", label: "Balls (circles)")], caption: nil),
            .tiles([TileGroup(notation: "1B 2B 3B 4B 5B", label: "Sticks (bamboo)")], caption: nil),
            .tiles([TileGroup(notation: "1C 2C 3C 4C 5C", label: "Characters (萬)")], caption: nil),
            .text("Every tile has a small corner index — the number and a suit mark (● Balls, | Sticks, 萬 Characters) — so you can read it at a glance."),
            .flower("All the other tiles (winds, dragons, flowers and seasons) are Flowers in this game. They are never part of your hand — see the next lesson."),
        ]),
        Lesson(id: "flowers", title: "Flowers", icon: "camera.macro", blocks: [
            .flower("When you receive a Flower, it is set aside face-up and you automatically get a replacement tile from the back of the wall. The app does this for you."),
            .text("Your Flower count shows next to your name (花×2). Flowers never help complete a hand, but winning with no Flowers at all is worth a bonus marker."),
        ]),
        Lesson(id: "turn", title: "Your turn", icon: "arrow.triangle.2.circlepath", blocks: [
            .bullets([
                "Play goes around the table: East, South, West, North.",
                "The dealer starts with 17 tiles and simply discards first.",
                "Everyone else draws one tile (the app draws for you), then discards one.",
                "To discard, tap a tile to lift it, then tap it again or press Discard.",
                "Your newest tile sits slightly apart on the right so you can spot it.",
                "Discarded tiles land in front of the player who threw them — that row is their \"river\".",
            ]),
            .text("The game always waits for you. There is no timer."),
        ]),
        Lesson(id: "sets", title: "Sets and pairs", icon: "square.stack.3d.up", blocks: [
            .text("There are three kinds of set:"),
            .tiles([
                TileGroup(notation: "4B 5B 6B", label: "Chow"),
                TileGroup(notation: "7C 7C 7C", label: "Pung"),
                TileGroup(notation: "2D 2D 2D 2D", label: "Kang"),
            ], caption: nil),
            .bullets([
                "Chow — three numbers in a row in ONE suit. 8-9-1 does not wrap around, and suits never mix.",
                "Pung — three identical tiles.",
                "Kang — four identical tiles. It still counts as one set.",
                "Pair — two identical tiles. Every winning hand needs exactly one.",
            ]),
            .text("Beginner tip: tiles that are next to each other (like 4 and 5 Sticks) or matching (two 7 Characters) are worth keeping. A tile with nothing near it in its suit is usually the first to throw away."),
        ]),
        Lesson(id: "claims", title: "Claiming discards", icon: "hand.raised", blocks: [
            .text("When another player discards, you may grab that tile to finish a set — if it helps. The app asks you only when a claim is actually possible:"),
            .bullets([
                "Win — the tile completes your whole hand. Anyone can claim it.",
                "Pung — you hold two of the tile. Anyone can claim it.",
                "Kang — you hold three of the tile. Anyone can claim it.",
                "Chow — the tile completes a run. Only the player right after the discarder (the next to play) may Chow.",
            ]),
            .text("A claimed set is placed face-up for everyone to see, then you discard and play continues from you — even if that skips someone's turn. If the claim completed your whole hand, you can still press Win! instead of discarding."),
            .text("If two players want the same tile: Win beats Pung or Kang, which beats Chow. If two players both want to Win on it, the one next in turn order gets it. If your claim loses, the app tells you who beat you."),
        ]),
        Lesson(id: "kang", title: "Kang", icon: "square.grid.2x2", blocks: [
            .bullets([
                "Concealed Kang — all four came from your own draws. Declare it on your turn; others see four face-down tiles.",
                "Claimed Kang — you hold three and claim the fourth from a discard.",
                "Upgrade to Kang — on your turn, add the fourth tile to a Pung you already claimed.",
            ]),
            .text("Every Kang gives you a free replacement tile from the back of the wall, so a hand with a Kang holds one extra tile."),
            .text("Robbing the Kang: when someone upgrades a Pung, the other players get one chance to win on that fourth tile instead. And when the wall is empty, no Kang is allowed — there is no replacement tile left."),
        ]),
        Lesson(id: "winning", title: "Winning", icon: "trophy", blocks: [
            .text("As soon as your hand is five sets and a pair, you can win:"),
            .bullets([
                "Búnot — you completed it with a tile you drew yourself (self-draw). Worth more.",
                "Tódas — you completed it by claiming someone else's discard.",
                "Robbed Kang — you won on the tile someone added to their Kang.",
            ]),
            .text("Press Win! when it appears. Sets you claimed earlier still count toward your five."),
            .text("If the wall runs out before anyone wins, the hand is a draw and nobody scores."),
        ]),
        Lesson(id: "scoring", title: "Scoring", icon: "star.circle", blocks: [
            .text("Scores are counted in markers. Every item that applies is added together:"),
            .terms([
                (term: "Tódas · 1", meaning: "Won on a discard."),
                (term: "Búnot · 2", meaning: "Won with your own draw."),
                (term: "Robbed Kang · 1", meaning: "Won on a Kang upgrade."),
                (term: "All Chow · +1", meaning: "All five sets are runs."),
                (term: "All Pung · +1", meaning: "All five sets are triples or Kangs."),
                (term: "All Up · +1", meaning: "You never claimed a discard for a set (concealed Kangs are fine)."),
                (term: "Escalera · +1", meaning: "1-2-3, 4-5-6 and 7-8-9 runs all in one suit."),
                (term: "No Flower · +1", meaning: "You won without collecting a Flower."),
            ]),
            .text("If a hand can be read in more than one way, the app always counts the reading worth the most. Markers add up across hands on the scoreboard at the top of the table."),
        ]),
        Lesson(id: "dealer", title: "Dealer and rounds", icon: "dice", blocks: [
            .bullets([
                "The first dealer is chosen with a dice roll. The dealer's seat shows a dot (E ●).",
                "The dealer (máno) keeps the deal after winning or after a draw.",
                "When anyone else wins, the deal passes to the next player.",
                "Every four passes of the deal, the round wind moves East → South → West → North.",
            ]),
            .text("Play as many hands as you like. Your solo game is saved after every move, so you can leave and Resume later."),
        ]),
        Lesson(id: "glossary", title: "Glossary", icon: "character.book.closed", blocks: [
            .terms([
                (term: "Búnot", meaning: "A self-drawn win."),
                (term: "Tódas", meaning: "A win on another player's discard."),
                (term: "Máno", meaning: "The dealer."),
                (term: "Chow", meaning: "A run of three in one suit, e.g. 4-5-6 Sticks."),
                (term: "Pung", meaning: "Three identical tiles."),
                (term: "Kang", meaning: "Four identical tiles; draws a replacement."),
                (term: "Secret", meaning: "Another name for a concealed Kang."),
                (term: "Sagása", meaning: "Another name for upgrading a claimed Pung to a Kang."),
                (term: "Pair (eyes)", meaning: "Two identical tiles; every winning hand has one."),
                (term: "Escalera", meaning: "1-2-3, 4-5-6 and 7-8-9 in one suit."),
                (term: "Flower", meaning: "A bonus tile set aside and replaced; never part of a hand."),
                (term: "Wall", meaning: "The tiles still to be drawn. Its count is shown in the middle of the table."),
                (term: "River", meaning: "The row of a player's discards."),
                (term: "Balls · Sticks · Characters", meaning: "The three suits (dots, bamboo, crak)."),
                (term: "Waiting", meaning: "One tile away from winning. The coach tells you which tiles you need."),
                (term: "Siete Pares", meaning: "Seven pairs plus one set. Many tables play it, but it does not win in this app: you need five sets and a pair."),
            ]),
        ]),
    ]
}
