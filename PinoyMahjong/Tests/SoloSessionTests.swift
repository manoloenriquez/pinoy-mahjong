import Foundation
import Testing
import MahjongCore
@testable import PinoyMahjong

/// A renderer that draws nothing and counts what it was asked to do.
@MainActor
private final class CountingRenderer: BoardRenderer {
    private(set) var dealCount = 0
    private(set) var syncCount = 0
    private(set) var animationCount = 0

    func presentDeal(_ state: GameState) async {
        dealCount += 1
    }

    func animate(from old: GameState, to new: GameState, events: [GameEvent]) async {
        animationCount += 1
        // Not cancellable, like an SKAction that has already started.
        while holdsAnimations { await Task.yield() }
    }
    var holdsAnimations = false

    func sync(_ state: GameState, selected: HandTileSlot?) {
        syncCount += 1
    }

    func updateDisplay(_ display: BoardDisplay) {}
}

@MainActor
private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
    for _ in 0..<400 where !condition() {
        try? await Task.sleep(for: .milliseconds(5))
    }
}

/// A seed whose dice roll seats East as dealer, so the local player's
/// decision is the very first one of the hand.
private func eastDealerSeed() -> UInt64 {
    (1...100).first {
        GameState.newGame(seed: UInt64($0), rules: .standard).dealer == .east
    }.map(UInt64.init) ?? 1
}

/// Every test below reads or writes the ONE real solo save file
/// (`SessionStore.fileURL`). `.serialized` on this parent runs the whole
/// subtree one test at a time, so no child suite can clear or overwrite
/// another's fixture mid-test — Swift Testing otherwise runs suites in
/// parallel and `.serialized` on a leaf suite only orders its own tests.
@MainActor
@Suite("Solo session — shared on-disk save file", .serialized)
struct SoloSessionTests {

    // MARK: - Renderer startup lifecycle

    @MainActor
    @Suite("Renderer startup lifecycle")
    struct RendererStartup {
        @Test("New Game deals once and reattachment never restarts it")
        func newGameSinglePresentation() async {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let viewModel = GameViewModel()
            let firstRenderer = CountingRenderer()
            viewModel.startNewGame(seed: eastDealerSeed())
            viewModel.attachRenderer(firstRenderer)
            await waitUntil { firstRenderer.dealCount == 1 }

            #expect(firstRenderer.dealCount == 1)
            #expect(firstRenderer.syncCount == 0)

            // SwiftUI may report onAppear again for the same SpriteView.
            viewModel.attachRenderer(firstRenderer)
            #expect(firstRenderer.dealCount == 1)
            #expect(firstRenderer.syncCount == 0)

            // A genuinely new scene catches up statically without replaying deal.
            let replacementRenderer = CountingRenderer()
            viewModel.attachRenderer(replacementRenderer)
            #expect(replacementRenderer.dealCount == 0)
            #expect(replacementRenderer.syncCount == 1)
            viewModel.quitToMenu()
        }

        @Test("Resume syncs once without a deal")
        func resumeSingleSync() async {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let game = GameState.newGame(seed: eastDealerSeed(), rules: .standard)
            SessionStore.save(SessionState(game: game))

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.resumeSavedSession()
            viewModel.attachRenderer(renderer)
            await waitUntil { renderer.syncCount == 1 }

            #expect(renderer.syncCount == 1)
            #expect(renderer.dealCount == 0)
            viewModel.quitToMenu()
        }

        @Test("A finished save restores its board and result without a deal")
        func finishedResumeSingleSync() {
            SessionStore.clear()
            defer { SessionStore.clear() }

            var game = GameState.newGame(seed: eastDealerSeed(), rules: .standard)
            game.phase = .finished(.drawn)
            SessionStore.save(SessionState(game: game, handsPlayed: 1))

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.resumeSavedSession()
            viewModel.attachRenderer(renderer)

            #expect(viewModel.outcome == .drawn)
            #expect(renderer.syncCount == 1)
            #expect(renderer.dealCount == 0)
            viewModel.quitToMenu()
        }
    }

    // MARK: - Input lock

    @MainActor
    @Suite("Human input lock")
    struct InputLock {
        @Test("A second discard tapped before the first commits is ignored")
        func doubleDiscardIsOneDiscard() async throws {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.startNewGame(seed: eastDealerSeed())
            viewModel.attachRenderer(renderer)
            await waitUntil { viewModel.isHumanTurn }
            #expect(viewModel.isHumanTurn)

            let slots = viewModel.handSlots
            try #require(slots.count == 17)
            let first = slots[0]
            let second = try #require(slots.first { $0.tile != first.tile })

            viewModel.tileTapped(first)
            viewModel.confirmDiscard()
            // Same main-actor turn: the commit task has not run yet.
            #expect(viewModel.humanActionInFlight)
            #expect(!viewModel.isHumanTurn)
            #expect(!viewModel.humanCanDeclareWin)
            viewModel.tileTapped(second)   // ignored: not the human's turn now
            viewModel.confirmDiscard()     // ignored: nothing selected

            await waitUntil {
                if case .readyToDiscard(.east) = viewModel.state?.phase { return false }
                return true
            }
            let east = try #require(viewModel.state?[.east])
            #expect(east.concealed.count == 16, "exactly one tile left the hand")
            let discarded = east.discards.last ?? {
                if case .awaitingClaims(let tile, .east, _) = viewModel.state?.phase { return tile }
                return nil
            }()
            #expect(discarded == nil || discarded == first.tile)
            #expect(!viewModel.humanActionInFlight)
            viewModel.quitToMenu()
        }

        @Test("A tap on a tile that already left the hand selects nothing")
        func staleTileTap() async throws {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.startNewGame(seed: eastDealerSeed())
            viewModel.attachRenderer(renderer)
            await waitUntil { viewModel.isHumanTurn }
            let held = Set(viewModel.handSlots.map(\.tile))
            let absent = try #require((1...9).map { Tile.suited(.dots, $0) }.first { !held.contains($0) })
            viewModel.tileTapped(HandTileSlot(concealedIndex: 0, tile: absent, isDrawn: false))
            #expect(viewModel.selectedHandTile == nil)
            viewModel.quitToMenu()
        }

        @Test("An abandoned game's last animation can't touch the new game")
        func abandonedMoveLeavesNewGameAlone() async throws {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.startNewGame(seed: eastDealerSeed())
            viewModel.attachRenderer(renderer)
            await waitUntil { viewModel.isHumanTurn }
            renderer.holdsAnimations = true
            viewModel.tileTapped(viewModel.handSlots[0])
            viewModel.confirmDiscard()
            await waitUntil { renderer.animationCount == 1 }
            #expect(renderer.animationCount == 1)

            viewModel.quitToMenu()
            viewModel.startNewGame(seed: eastDealerSeed())
            viewModel.attachRenderer(renderer)
            let fresh = try #require(viewModel.state)
            renderer.holdsAnimations = false
            try await Task.sleep(for: .milliseconds(300))
            #expect(viewModel.state == fresh, "nothing moved until the player does")
            #expect(viewModel.isHumanTurn)
            #expect(renderer.animationCount == 1)
            viewModel.quitToMenu()
        }
    }

    // MARK: - Save / resume contract

    /// FR-SAVE-01..04, NFR-05/06: the file round-trips exactly, a resume
    /// lands on the same decision — including inside an open claim window
    /// and a rob-the-kang window — and an unreadable file is never offered
    /// as Resume.
    @MainActor
    @Suite("Session persistence")
    struct Persistence {
        private let filler = "1C 1C 2C 3C 4C 5C 6C 8C 9C 9C 1B 2B 4B 6B 8B 9B"

        /// South has just discarded 5 Balls; East (the local seat) holds a
        /// pair of them, so a Pung is legal. West and North hold inert filler.
        private func claimWindowState() -> GameState {
            let discard = Tile.tiles("5D")[0]
            var players = Seat.allCases.map { Player(seat: $0) }
            players[Seat.east.rawValue].concealed = Tile.tiles("5D 5D 1C 2C 3C 4C 6C 7C 8C 9C 1B 2B 3B 4B 6B 8B")
            players[Seat.south.rawValue].concealed = Tile.tiles("1D 2D 4D 6D 7D 8D 1B 2B 4B 5B 7B 8B 1C 2C 4C 5C")
            players[Seat.west.rawValue].concealed = Tile.tiles(filler)
            players[Seat.north.rawValue].concealed = Tile.tiles(filler)
            return GameState(
                players: players,
                wall: Wall(tiles: Tile.tiles("3C 3C 6C 6C 7C 7C")),
                dealer: .south,
                roundWind: .east,
                turn: .south,
                phase: .awaitingClaims(discard: discard, by: .south, responses: [:]),
                rng: SeededRNG(seed: 0),
                seed: 0
            )
        }

        /// South promotes an exposed 5 Balls pung to a kang while East is
        /// waiting on exactly that tile — the rob window opens for East.
        private func kangRobState() throws -> GameState {
            let tile = Tile.tiles("5D")[0]
            var players = Seat.allCases.map { Player(seat: $0) }
            players[Seat.south.rawValue] = Player(
                seat: .south,
                concealed: [tile] + Tile.tiles("1C 1C 2C 3C 4C 6C 7C 8C 9C 9C 1B 2B 4B"),
                melds: [Meld(kind: .pung, tiles: [tile, tile, tile], isExposed: true)]
            )
            players[Seat.east.rawValue].concealed = Tile.tiles("1D 2D 3D 4D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 9C 9C")
            players[Seat.west.rawValue].concealed = Tile.tiles(filler)
            players[Seat.north.rawValue].concealed = Tile.tiles(filler)
            let ready = GameState(
                players: players,
                wall: Wall(tiles: Tile.tiles("7C")),
                dealer: .south,
                roundWind: .east,
                turn: .south,
                phase: .readyToDiscard(seat: .south),
                rng: SeededRNG(seed: 0),
                seed: 0
            )
            guard case .applied(let opened, _) = Reducer.apply(.declareKang(tile), to: ready, rules: .standard) else {
                throw TestError.setup("added kang rejected")
            }
            guard case .awaitingKangRob = opened.phase else {
                throw TestError.setup("expected a rob window, got \(opened.phase)")
            }
            return opened
        }

        private enum TestError: Error { case setup(String) }

        // MARK: File format

        @Test("A session round-trips through the file exactly")
        func roundTrip() {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let original = SessionState(
                game: GameState.newGame(seed: 42, rules: .standard),
                markers: [3, 0, 1, 0],
                handsPlayed: 2,
                dealPasses: 1,
                discardLog: [DiscardRef(seat: .south, index: 0), DiscardRef(seat: .east, index: 0)],
                difficulty: .hard
            )
            SessionStore.save(original)
            #expect(SessionStore.hasSession)
            #expect(SessionStore.load() == original)
            #expect(SessionStore.load()?.version == SessionState.currentVersion)
        }

        @Test("A save without a version key (pre-versioning) still loads")
        func legacyLoads() throws {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let data = try JSONEncoder().encode(SessionState(game: GameState.newGame(seed: 7, rules: .standard)))
            // Strip the key textually: a JSONSerialization round-trip could
            // reformat the 64-bit RNG state, which is not what's under test.
            let versionField = "\"version\":\(SessionState.currentVersion)"
            let legacy = String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: versionField + ",", with: "")
                .replacingOccurrences(of: "," + versionField, with: "")
            #expect(!legacy.contains("\"version\""))
            try Data(legacy.utf8).write(to: SessionStore.fileURL)

            let loaded = try #require(SessionStore.load())
            #expect(loaded.version == 1)
            #expect(loaded.game.seed == 7)
        }

        @Test("A corrupt file is cleared and never offered as Resume")
        func corruptFileCleared() {
            SessionStore.clear()
            defer { SessionStore.clear() }

            try? Data("not a session".utf8).write(to: SessionStore.fileURL)
            #expect(!SessionStore.hasSession)
            #expect(!FileManager.default.fileExists(atPath: SessionStore.fileURL.path))

            // Plant it again so the view model itself meets the corrupt file.
            try? Data("not a session".utf8).write(to: SessionStore.fileURL)
            let viewModel = GameViewModel()
            #expect(!viewModel.hasSavedSession)
            viewModel.resumeSavedSession()
            #expect(viewModel.state == nil)
            #expect(!viewModel.hasSavedSession)
        }

        @Test("A save from a newer app format is refused and cleared")
        func newerFormatRefused() {
            SessionStore.clear()
            defer { SessionStore.clear() }

            var future = SessionState(game: GameState.newGame(seed: 9, rules: .standard))
            future.version = SessionState.currentVersion + 1
            SessionStore.save(future)
            #expect(SessionStore.load() == nil)
            #expect(!SessionStore.hasSession)
            #expect(!FileManager.default.fileExists(atPath: SessionStore.fileURL.path))
        }

        @Test("A save that decodes but can't be played is refused and cleared")
        func damagedSaveRefused() throws {
            defer { SessionStore.clear() }
            var badTile = SessionState(game: GameState.newGame(seed: 9, rules: .standard))
            badTile.game[.west].concealed[0] = .suited(.bamboo, 10)
            var noScores = SessionState(game: GameState.newGame(seed: 9, rules: .standard))
            noScores.markers = []
            var hugeCount = SessionState(game: GameState.newGame(seed: 9, rules: .standard))
            hugeCount.handsPlayed = .max
            var hugeFlowers = SessionState(game: GameState.newGame(seed: 9, rules: .standard))
            hugeFlowers.game[.east].flowerCount = .max
            for damaged in [badTile, noScores, hugeCount, hugeFlowers] {
                SessionStore.clear()
                try JSONEncoder().encode(damaged).write(to: SessionStore.fileURL)
                #expect(SessionStore.load() == nil)
                #expect(!SessionStore.hasSession)
            }
        }

        // MARK: Resume lands on the same decision

        @Test("Losing a claim is still announced after a resume")
        func submittedClaimSurvivesResume() async {
            SessionStore.clear()
            defer { SessionStore.clear() }

            // East's Pung is in; South's neighbour West, holding the win, is
            // yet to answer and takes the tile.
            var game = claimWindowState()
            game[.west].concealed = Tile.tiles("5D 1B 1B 1B 2B 3B 4B 5B 6B 7B 1C 2C 3C 7C 8C 9C")
            game.phase = .awaitingClaims(
                discard: Tile.tiles("5D")[0], by: .south, responses: [.east: .claim(.pung), .north: .pass]
            )
            SessionStore.save(SessionState(game: game, difficulty: .hard))
            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.selectSpeed(.fast)
            viewModel.resumeSavedSession()
            viewModel.attachRenderer(renderer)
            await waitUntil { viewModel.claimLostNotice != nil }
            #expect(viewModel.claimLostNotice != nil)
            viewModel.quitToMenu()
        }

        @Test("Resume inside an open claim window re-prompts the claim")
        func resumeInClaimWindow() async {
            SessionStore.clear()
            defer { SessionStore.clear() }

            SessionStore.save(SessionState(game: claimWindowState(), markers: [0, 2, 0, 0], handsPlayed: 1, difficulty: .easy))

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.selectSpeed(.fast)
            viewModel.resumeSavedSession()
            viewModel.attachRenderer(renderer)
            await waitUntil { viewModel.claimPrompt != nil }

            let prompt = viewModel.claimPrompt
            #expect(prompt != nil, "resume never reached East's claim decision")
            #expect(prompt?.source == .discard)
            #expect(prompt?.by == .south)
            #expect(prompt?.claims.contains(.pung) == true)
            #expect(viewModel.markers == [0, 2, 0, 0])
            #expect(viewModel.handsPlayed == 1)
            viewModel.quitToMenu()
        }

        @Test("Resume inside a rob-the-kang window re-prompts the rob")
        func resumeInKangRobWindow() async throws {
            SessionStore.clear()
            defer { SessionStore.clear() }

            SessionStore.save(SessionState(game: try kangRobState()))

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.selectSpeed(.fast)
            viewModel.resumeSavedSession()
            viewModel.attachRenderer(renderer)
            await waitUntil { viewModel.claimPrompt != nil }

            let prompt = viewModel.claimPrompt
            #expect(prompt != nil, "resume never reached East's rob decision")
            #expect(prompt?.source == .addedKang)
            #expect(prompt?.by == .south)
            #expect(prompt?.claims == [.win])
            viewModel.quitToMenu()
        }

        @Test("Every committed action rewrites the file before play continues")
        func savedAfterEveryCommit() async {
            SessionStore.clear()
            defer { SessionStore.clear() }

            let viewModel = GameViewModel()
            let renderer = CountingRenderer()
            viewModel.selectSpeed(.fast)
            viewModel.startNewGame(seed: eastDealerSeed())
            #expect(viewModel.hasSavedSession)
            let before = SessionStore.load()
            #expect(before?.game == viewModel.state)

            // East deals, so it is our discard right away.
            viewModel.attachRenderer(renderer)
            #expect(viewModel.isHumanTurn)
            let tile = viewModel.handSlots.first?.tile
            #expect(tile != nil)
            if let tile {
                viewModel.tileTapped(tile)
                viewModel.confirmDiscard()
            }
            // The commit runs on the loop task; once the state has moved, the
            // file was rewritten in the same synchronous stretch (before any
            // animation await), so on-disk must equal in-memory right now.
            await waitUntil { viewModel.state != before?.game }
            let after = SessionStore.load()
            #expect(after?.game != before?.game, "discard was never committed")
            #expect(after?.game == viewModel.state, "file lags the committed state")
            viewModel.quitToMenu()
        }
    }
}
