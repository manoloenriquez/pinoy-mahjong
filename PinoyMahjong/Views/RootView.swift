import SwiftUI
import MahjongCore

struct RootView: View {
    @State private var viewModel = GameViewModel()

    var body: some View {
        ZStack {
            if viewModel.state == nil {
                MainMenuView(viewModel: viewModel)
                    .transition(.opacity)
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
