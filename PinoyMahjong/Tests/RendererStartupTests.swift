import Foundation
import Testing
import MahjongCore
@testable import PinoyMahjong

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
    }

    func sync(_ state: GameState, selected: HandTileSlot?) {
        syncCount += 1
    }

    func updateDisplay(_ display: BoardDisplay) {}
}

@MainActor
@Suite("Renderer startup lifecycle", .serialized)
struct RendererStartupTests {
    private func eastDealerSeed() -> UInt64 {
        (1...100).first {
            GameState.newGame(seed: UInt64($0), rules: .standard).dealer == .east
        }.map(UInt64.init) ?? 1
    }

    private func waitForRenderer(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    @Test("New Game deals once and reattachment never restarts it")
    func newGameSinglePresentation() async {
        SessionStore.clear()
        defer { SessionStore.clear() }

        let viewModel = GameViewModel()
        let firstRenderer = CountingRenderer()
        viewModel.startNewGame(seed: eastDealerSeed())
        viewModel.attachRenderer(firstRenderer)
        await waitForRenderer { firstRenderer.dealCount == 1 }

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
        await waitForRenderer { renderer.syncCount == 1 }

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
