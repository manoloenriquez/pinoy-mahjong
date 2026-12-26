import SwiftUI
import SpriteKit
import UIKit
import MahjongCore

struct RootView: View {
    @State private var viewModel = GameViewModel()
    @State private var lobby: LobbyViewModel?
    @Environment(\.scenePhase) private var scenePhase

    /// A locked phone is a backgrounded phone, and that leaves the table. Keep
    /// the screen on while waiting for the others in a lobby or a nearby game.
    private var keepsScreenAwake: Bool {
        lobby != nil || (viewModel.isMultiplayer && viewModel.multiplayerEnded == nil)
    }

    var body: some View {
        ZStack {
            if viewModel.state == nil {
                if let lobby {
                    LobbyView(lobby: lobby, gameViewModel: viewModel) {
                        self.lobby = nil
                    }
                    .transition(.opacity)
                } else {
                    MainMenuView(viewModel: viewModel) { mode in
                        openLobby(mode)
                    }
                    // Warm the SpriteKit/Metal pipeline and the tile-texture
                    // cache while the player reads the menu, so New Game goes
                    // straight to the deal instead of a cold-start stall.
                    .background(WarmupView())
                }
            } else {
                // Deliberately no menu↔game crossfade: animating opacity over
                // the SpriteKit view during its warm-start reads as a stutter,
                // and the deal animation is the transition.
                GameContainerView(viewModel: viewModel)
            }
        }
        .onChange(of: keepsScreenAwake, initial: true) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        // Backgrounding is a disconnect in multiplayer (FR-MP-12): a lobby
        // is abandoned and a table is left cleanly. Only `.background`
        // counts — `.inactive` (Control Center, Siri, an incoming-call
        // banner) is ignored so a brief interruption never ends a game.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            if let lobby {
                lobby.cancel()
                self.lobby = nil
            }
            viewModel.handleAppBackgrounded()
        }
    }

    private func openLobby(_ mode: LobbyViewModel.Mode) {
        let lobby = LobbyViewModel(mode: mode, playerName: viewModel.playerName)
        lobby.onStartGame = { config, transport, isHost in
            viewModel.startMultiplayerGame(config: config, transport: transport, isHost: isHost)
            self.lobby = nil
        }
        self.lobby = lobby
    }
}

/// A near-invisible 2×2 SpriteView: presenting any scene compiles the
/// process-wide Metal pipeline SpriteKit needs later, which is the bulk of the
/// first game's start-up hitch.
private struct WarmupView: View {
    @State private var scene: SKScene = {
        let scene = SKScene(size: CGSize(width: 40, height: 40))
        scene.backgroundColor = .clear
        // Draw an actual textured tile, not an empty scene: the board's
        // start-up hitch is Metal compiling the TEXTURED-sprite pipeline and
        // uploading tile textures to the GPU on first draw. An empty warm-up
        // scene compiles neither. One real sprite here does both while the
        // player reads the menu, so New Game goes straight to the deal.
        let node = SKSpriteNode(texture: TileArt.face(for: .suited(.dots, 1)))
        node.size = CGSize(width: 24, height: 32)
        node.position = CGPoint(x: 20, y: 20)
        scene.addChild(node)
        return scene
    }()

    var body: some View {
        SpriteView(scene: scene, options: [.allowsTransparency])
            .frame(width: 40, height: 40)
            .opacity(0.02)
            .allowsHitTesting(false)
            .onAppear {
                TileArt.prewarm()
            }
    }
}

/// Display names for the current game's seating. Solo games use the default
/// arrangement (the local player east, bots elsewhere); multiplayer games
/// reconfigure per session with peer display names. MainActor-confined — one
/// game at a time, display-only, never authoritative.
@MainActor
enum SeatNames {
    /// Bot names assigned in seat order after the local player.
    static let botPool = ["Marlon", "Nena", "Turing"]

    private(set) static var localSeat: Seat = .east
    private(set) static var names: [Seat: String] = SeatNames.defaultNames(localSeat: .east)

    static func configure(localSeat: Seat, names: [Seat: String]) {
        self.localSeat = localSeat
        self.names = names
    }

    /// The solo arrangement: "You" at the local seat, bots around the table.
    static func defaultNames(localSeat: Seat) -> [Seat: String] {
        var names: [Seat: String] = [localSeat: "You"]
        var pool = botPool.makeIterator()
        var seat = localSeat.next
        while seat != localSeat {
            names[seat] = pool.next() ?? "Bot"
            seat = seat.next
        }
        return names
    }

    static func name(for seat: Seat) -> String {
        names[seat] ?? "—"
    }

    /// Compact form for chips and on-board labels: capped with a trailing
    /// ellipsis so a long name never wraps ("Marlonlong" → "Marlon…"). Full
    /// `name(for:)` stays for prose (e.g. ActionPhrases).
    static func shortName(for seat: Seat, max: Int = 10) -> String {
        let full = name(for: seat)
        return full.count > max ? String(full.prefix(max)) + "…" : full
    }
}
