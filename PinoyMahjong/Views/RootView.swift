import SwiftUI
import SpriteKit
import MahjongCore

struct RootView: View {
    @State private var viewModel = GameViewModel()

    var body: some View {
        ZStack {
            if viewModel.state == nil {
                MainMenuView(viewModel: viewModel)
                    .transition(.opacity)
                    // Warm the SpriteKit/Metal pipeline and the tile-texture
                    // cache while the player reads the menu, so New Game goes
                    // straight to the deal instead of a cold-start stall.
                    .background(WarmupView())
            } else {
                GameContainerView(viewModel: viewModel)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: viewModel.state == nil)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

/// A near-invisible 2×2 SpriteView: presenting any scene compiles the
/// process-wide Metal pipeline SpriteKit needs later, which is the bulk of the
/// first game's start-up hitch.
private struct WarmupView: View {
    @State private var scene: SKScene = {
        let scene = SKScene(size: CGSize(width: 2, height: 2))
        scene.backgroundColor = .clear
        return scene
    }()

    var body: some View {
        SpriteView(scene: scene, options: [.allowsTransparency])
            .frame(width: 2, height: 2)
            .opacity(0.01)
            .allowsHitTesting(false)
            .onAppear {
                TileArt.prewarm()
            }
    }
}

/// Display names for the fixed seating: the human is always east, rendered at
/// the bottom of the board.
enum SeatNames {
    static func name(for seat: Seat) -> String {
        switch seat {
        case .east: "You"
        case .south: "Marlon"
        case .west: "Nena"
        case .north: "Turing"
        }
    }
}
