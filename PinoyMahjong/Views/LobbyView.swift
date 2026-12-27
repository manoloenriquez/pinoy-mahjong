import SwiftUI
import UIKit
import MahjongCore
import MahjongNet

/// Pre-game multiplayer screen: hosting shows the table filling up (Start is
/// always available — bots take the empty seats); joining shows nearby hosts,
/// then the live roster while waiting for the host to start.
struct LobbyView: View {
    let lobby: LobbyViewModel
    let gameViewModel: GameViewModel
    let onClose: () -> Void

    private let gold = Color(red: 0.95, green: 0.75, blue: 0.25)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.25, blue: 0.18), Color(red: 0.04, green: 0.14, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                Text(lobby.mode == .host ? "Host a Table" : "Join a Table")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                if lobby.discoveryFailed {
                    discoveryFailedContent
                } else if lobby.mode == .host {
                    hostContent
                } else {
                    joinContent
                }

                Button {
                    lobby.cancel()
                    onClose()
                } label: {
                    Text("Back")
                        .font(.subheadline.bold())
                        .frame(width: 160)
                        .padding(.vertical, 9)
                        .background(.white.opacity(0.15), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .padding(.vertical, 16)
        }
    }

    // MARK: - Local Network permission

    /// Advertising/browsing never started — nearly always because Local
    /// Network access is off for the app. Say so plainly and offer the fix.
    private var discoveryFailedContent: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(gold)
                .accessibilityHidden(true)
            Text("Pinoy Mahjong can't look for nearby players.")
                .font(.headline)
                .foregroundStyle(.white)
            Text("Turn on Local Network for Pinoy Mahjong in Settings, and make sure Wi-Fi or Bluetooth is on. No internet connection is needed.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.75))
                .frame(maxWidth: 460)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("Open Settings")
                    .font(.subheadline.bold())
                    .frame(width: 200)
                    .padding(.vertical, 10)
                    .background(gold, in: Capsule())
                    .foregroundStyle(.black)
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - Host

    private var hostContent: some View {
        VStack(spacing: 10) {
            seatGrid

            HStack(spacing: 6) {
                Text("Difficulty")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.7))
                ForEach(Difficulty.allCases, id: \.self) { option in
                    Button {
                        gameViewModel.selectDifficulty(option)
                    } label: {
                        Text(option.label)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                option == gameViewModel.difficulty ? AnyShapeStyle(gold) : AnyShapeStyle(.white.opacity(0.12)),
                                in: Capsule()
                            )
                            .foregroundStyle(option == gameViewModel.difficulty ? .black : .white)
                    }
                }
            }

            Button {
                lobby.startGame(difficulty: gameViewModel.difficulty)
            } label: {
                Text(lobby.roster.count > 1 ? "Start Game" : "Start with Bots")
                    .font(.title3.bold())
                    .frame(width: 220)
                    .padding(.vertical, 11)
                    .background(gold, in: Capsule())
                    .foregroundStyle(Color(red: 0.25, green: 0.15, blue: 0.02))
            }

            Text("Friends nearby can tap Join on their device — no internet needed. Bots fill any empty seats.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))
        }
    }

    /// All four seats: the host, joined players, and bot placeholders.
    private var seatGrid: some View {
        HStack(spacing: 10) {
            ForEach(Seat.allCases, id: \.self) { seat in
                let player = lobby.roster.first { $0.seat == seat }
                VStack(spacing: 3) {
                    Image(systemName: player == nil ? "desktopcomputer" : "person.fill")
                        .font(.title3)
                        .foregroundStyle(player == nil ? .white.opacity(0.45) : gold)
                    Text(playerLabel(player))
                        .font(.caption.bold())
                        .lineLimit(1)
                        .foregroundStyle(player == nil ? .white.opacity(0.5) : .white)
                    Text(windName(seat))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(width: 88)
                .padding(.vertical, 10)
                .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func playerLabel(_ player: LobbyPlayer?) -> String {
        guard let player else { return "Bot" }
        return player.id == lobby.localPeerID ? "You" : player.name
    }

    private func windName(_ seat: Seat) -> String {
        switch seat {
        case .east: "East"
        case .south: "South"
        case .west: "West"
        case .north: "North"
        }
    }

    // MARK: - Join

    @ViewBuilder
    private var joinContent: some View {
        if let error = lobby.errorMessage {
            Text(error)
                .font(.footnote.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.92), in: Capsule())
                .foregroundStyle(.black)
        }

        switch lobby.joinStage {
        case .browsing:
            if lobby.foundHosts.isEmpty {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                    Text("Looking for nearby tables…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Ask the host to open “Host a Table” and stay within a few metres.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                }
                .padding(.vertical, 20)
            } else {
                VStack(spacing: 8) {
                    ForEach(lobby.foundHosts, id: \.id) { host in
                        Button {
                            lobby.join(hostID: host.id)
                        } label: {
                            Label("\(host.name)'s table", systemImage: "person.2.wave.2")
                                .font(.subheadline.bold())
                                .frame(width: 240)
                                .padding(.vertical, 10)
                                .background(gold, in: Capsule())
                                .foregroundStyle(.black)
                        }
                    }
                }
            }

        case .connecting(let hostID):
            VStack(spacing: 8) {
                ProgressView()
                    .tint(.white)
                Text("Joining \(lobby.hostName(hostID))'s table…")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.vertical, 20)

        case .waiting:
            VStack(spacing: 10) {
                seatGrid
                HStack(spacing: 6) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(0.8)
                    Text("Waiting for the host to start…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }
}
