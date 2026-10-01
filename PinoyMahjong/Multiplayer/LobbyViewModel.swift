import Foundation
import Observation
import MahjongCore
import MahjongNet

/// Pre-game multiplayer state: hosting (advertise, collect joiners, start) or
/// joining (browse, connect, wait for the host's start). Owns the transport
/// until the game begins, then hands it to the GameViewModel.
@MainActor
@Observable
final class LobbyViewModel {
    enum Mode {
        case host
        case join
    }

    enum JoinStage: Equatable {
        case browsing
        case connecting(hostID: String)
        case waiting          // connected; roster flows, host will start
    }

    let mode: Mode
    private(set) var roster: [LobbyPlayer] = []
    /// Joiner-only: discovered hosts as (peerID, clean display name).
    private(set) var foundHosts: [(id: String, name: String)] = []
    private(set) var joinStage: JoinStage = .browsing
    private(set) var errorMessage: String?
    /// Advertising/browsing failed to start (Local Network permission off).
    /// Shown with a button to Settings; nothing else on this screen works.
    private(set) var discoveryFailed = false
    /// Joiner: gives up on an invitation MultipeerConnectivity never answers.
    private var joinTimeout: Task<Void, Never>?
    static let joinTimeoutSeconds: Double = 25

    /// Fires when the game starts (host tapped Start / start message arrived).
    /// The receiver takes ownership of the transport.
    var onStartGame: ((GameConfig, MultipeerTransport, _ isHost: Bool) -> Void)?

    private let transport: MultipeerTransport
    /// Joiners in join order — determines seat assignment (south, west,
    /// north). The host is always east.
    private var joiners: [(id: String, name: String)] = []
    private var started = false
    /// Joiner-only: the host we invited. Lobby control messages (`roster`,
    /// `start`, `gameEnded`) are honored ONLY from this peer — every session
    /// member is mutually connected, so without this binding a fellow joiner
    /// could push a fake roster or start the game with its own config.
    private var invitedHostID: String?

    var localPlayerName: String {
        transport.displayName
    }

    var localPeerID: String {
        transport.localPeerID
    }

    init(mode: Mode, playerName: String) {
        self.mode = mode
        self.transport = MultipeerTransport(mode: mode == .host ? .host : .joiner, displayName: playerName)
        wireTransport()
        if mode == .host {
            rebuildRoster()
        }
        transport.start()
    }

    /// Tear down without starting a game (user backed out).
    func cancel() {
        joinTimeout?.cancel()
        joinTimeout = nil
        transport.disconnect()
    }

    /// Display name of a discovered host, for "Connecting to Kap's table…".
    func hostName(_ hostID: String) -> String {
        foundHosts.first { $0.id == hostID }?.name ?? Self.cleanName(hostID)
    }

    // MARK: - Host

    private static let joinerSeats: [Seat] = [.south, .west, .north]

    private func rebuildRoster() {
        var roster = [LobbyPlayer(id: transport.localPeerID, name: localPlayerName, seat: .east)]
        for (index, joiner) in joiners.enumerated() {
            roster.append(LobbyPlayer(id: joiner.id, name: joiner.name, seat: Self.joinerSeats[index]))
        }
        self.roster = roster
        transport.broadcast(.roster(roster))
    }

    /// Start with however many humans are here — bots fill every empty seat.
    func startGame(difficulty: Difficulty) {
        guard mode == .host, !started else { return }
        started = true
        var seats: [Seat: SeatAssignment] = [:]
        for player in roster {
            seats[player.seat] = .peer(id: player.id, name: player.name)
        }
        var botNames = SeatNames.botPool.makeIterator()
        for seat in Seat.allCases where seats[seat] == nil {
            seats[seat] = .bot(name: botNames.next() ?? "Bot")
        }
        let config = GameConfig(
            seed: UInt64.random(in: .min ... .max),
            difficultyRaw: difficulty.rawValue,
            seats: seats
        )
        transport.stopDiscovery()
        transport.broadcast(.start(config))
        onStartGame?(config, transport, true)
    }

    // MARK: - Joiner

    func join(hostID: String) {
        guard mode == .join, joinStage == .browsing else { return }
        joinStage = .connecting(hostID: hostID)
        invitedHostID = hostID
        errorMessage = nil
        transport.invite(hostID)
        joinTimeout?.cancel()
        joinTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.joinTimeoutSeconds))
            guard !Task.isCancelled, let self, self.joinStage == .connecting(hostID: hostID) else { return }
            self.returnToBrowsing(error: "\(self.hostName(hostID)) didn't answer. Make sure you're both nearby, then try again.")
        }
    }

    /// Joiner-only: back out of the current table but keep browsing.
    private func returnToBrowsing(error: String?) {
        joinTimeout?.cancel()
        joinTimeout = nil
        errorMessage = error
        roster = []
        joinStage = .browsing
        invitedHostID = nil
        transport.leaveSession()
    }

    // MARK: - Transport wiring

    private func wireTransport() {
        transport.onMessage = { [weak self] peerID, message in
            self?.handle(message, from: peerID)
        }
        transport.onPeerChange = { [weak self] peerID, connected in
            self?.handlePeerChange(peerID, connected: connected)
        }
        transport.onFoundHost = { [weak self] hostID in
            guard let self, self.mode == .join else { return }
            if !self.foundHosts.contains(where: { $0.id == hostID }) {
                self.foundHosts.append((id: hostID, name: Self.cleanName(hostID)))
            }
        }
        transport.onLostHost = { [weak self] hostID in
            self?.foundHosts.removeAll { $0.id == hostID }
        }
        transport.onDiscoveryFailed = { [weak self] in
            self?.discoveryFailed = true
        }
    }

    /// MCPeerID names carry a uniqueness suffix ("Kap's iPhone#3f2a") — show
    /// the clean part until `hello`/roster supplies the real name.
    static func cleanName(_ peerID: String) -> String {
        peerID.split(separator: "#").dropLast().joined(separator: "#").ifEmpty(peerID)
    }

    private func handle(_ message: NetMessage, from peerID: String) {
        // Joiners honor lobby control messages only from the invited host.
        if mode == .join, peerID != invitedHostID {
            return
        }
        switch (mode, message) {
        case (.host, .hello(let name, let version)):
            guard MessageCodec.isCompatible(peerVersion: version) else {
                transport.send(.gameEnded(reason: "Different app versions — update Pinoy Mahjong on both devices."), to: peerID)
                return
            }
            guard !started, joiners.count < Self.joinerSeats.count, !joiners.contains(where: { $0.id == peerID }) else {
                transport.send(.gameEnded(reason: "This table is full."), to: peerID)
                return
            }
            joiners.append((id: peerID, name: name))
            rebuildRoster()

        case (.join, .roster(let roster)):
            self.roster = roster
            joinStage = .waiting
            joinTimeout?.cancel()
            joinTimeout = nil

        case (.join, .start(let config)):
            guard !started else { return }
            // Only enter a game we're actually seated at: a rejected-but-
            // connected joiner, or one whose hello raced the host's Start,
            // is not in the config — entering anyway would make it a ghost
            // whose default seat is the HOST's (ghost-east).
            let seated = config.seats.values.contains {
                if case .peer(let id, _) = $0 { id == localPeerID } else { false }
            }
            guard joinStage == .waiting, seated else {
                returnToBrowsing(error: "The table started without you.")
                return
            }
            started = true
            transport.stopDiscovery()
            onStartGame?(config, transport, false)

        case (.join, .gameEnded(let reason)):
            // Leave the session, not just the UI — staying connected would
            // keep every future broadcast (including `start`) flowing here.
            returnToBrowsing(error: reason)

        default:
            break
        }
    }

    private func handlePeerChange(_ peerID: String, connected: Bool) {
        guard !started else { return }
        switch mode {
        case .host:
            if !connected, joiners.contains(where: { $0.id == peerID }) {
                joiners.removeAll { $0.id == peerID }
                rebuildRoster()
            }
        case .join:
            if connected {
                // Connected to the host: introduce ourselves. (Fellow joiners
                // also surface here in a mesh session; their lobby ignores a
                // joiner's hello, so the extra sends are harmless.)
                transport.send(.hello(displayName: localPlayerName, protocolVersion: MessageCodec.protocolVersion), to: peerID)
            } else if peerID == invitedHostID, case .connecting = joinStage {
                returnToBrowsing(error: "Couldn't connect to \(hostName(peerID)). Try again.")
            } else if peerID == invitedHostID, joinStage == .waiting {
                returnToBrowsing(error: "\(hostName(peerID)) closed the table.")
            }
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
    }
}
