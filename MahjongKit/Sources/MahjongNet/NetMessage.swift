import MahjongCore

// The wire protocol for local-network multiplayer. Pure Codable value types —
// this target never imports MultipeerConnectivity (or any UI framework), so
// the whole protocol is unit-testable and transport-agnostic.
//
// Model: authoritative host + deterministic action replication. The host owns
// the canonical GameState, validates every action through the Reducer, and
// broadcasts `commit`s; every device (host included) applies committed
// actions through its own Reducer. Same seed + same action sequence ⇒
// bit-identical states, so only Actions travel on the happy path.
//
// Known v1 limitation (accepted): full GameState replication means a
// debugged/jailbroken device could read opponents' concealed hands. The UI
// renders remote hands as tile backs; for a friendly local game that is the
// chosen trade-off over a redacted-view engine change.

/// Who occupies a seat when the game starts.
public enum SeatAssignment: Codable, Sendable, Equatable {
    case peer(id: String, name: String)
    case bot(name: String)
}

/// One connected player in the lobby roster.
public struct LobbyPlayer: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var seat: Seat

    public init(id: String, name: String, seat: Seat) {
        self.id = id
        self.name = name
        self.seat = seat
    }
}

/// Everything a device needs to construct the identical opening state.
public struct GameConfig: Codable, Sendable, Equatable {
    public var seed: UInt64
    /// The host's difficulty setting (bots' skill), as `Difficulty.rawValue` —
    /// Difficulty is an app-side type.
    public var difficultyRaw: String
    public var seats: [Seat: SeatAssignment]

    public init(seed: UInt64, difficultyRaw: String, seats: [Seat: SeatAssignment]) {
        self.seed = seed
        self.difficultyRaw = difficultyRaw
        self.seats = seats
    }
}

/// A settled-discard reference (seat + index into that seat's river) — the
/// wire twin of the app's display-only `DiscardRef`.
public struct NetDiscardRef: Codable, Sendable, Equatable {
    public var seat: Seat
    public var index: Int

    public init(seat: Seat, index: Int) {
        self.seat = seat
        self.index = index
    }
}

/// Full-state recovery payload: the canonical state plus the app-side display
/// metadata that cannot be derived from GameState alone.
public struct SyncSnapshot: Codable, Sendable, Equatable {
    public var state: GameState
    /// The next commit sequence number the receiver should expect.
    public var nextSeq: Int
    public var discardLog: [NetDiscardRef]
    public var lastSettledDiscard: NetDiscardRef?
    public var markers: [Int]
    public var handsPlayed: Int
    public var dealPasses: Int

    public init(
        state: GameState,
        nextSeq: Int,
        discardLog: [NetDiscardRef],
        lastSettledDiscard: NetDiscardRef?,
        markers: [Int],
        handsPlayed: Int,
        dealPasses: Int
    ) {
        self.state = state
        self.nextSeq = nextSeq
        self.discardLog = discardLog
        self.lastSettledDiscard = lastSettledDiscard
        self.markers = markers
        self.handsPlayed = handsPlayed
        self.dealPasses = dealPasses
    }
}

/// Every message that travels between devices. Exactly one seat may act at
/// any moment (the engine serializes even the claim window), so the game
/// portion of the protocol is simply "one committed Action at a time".
public enum NetMessage: Codable, Sendable, Equatable {
    // Lobby
    /// Joiner → host, immediately after connecting.
    case hello(displayName: String, protocolVersion: Int)
    /// Host → all, on every roster change.
    case roster([LobbyPlayer])
    /// Host → all: the game begins with this exact configuration.
    case start(GameConfig)

    // Game
    /// Peer → host: the peer's own seat wants to take this action.
    case propose(action: Action, seq: Int)
    /// Host → all: this action is committed at this position in the log.
    /// `checksum` fingerprints the post-apply state for desync detection.
    case commit(action: Action, seq: Int, checksum: String)
    /// Host → proposer: the proposal was illegal or stale.
    case rejected(seq: Int, reason: String)
    /// Host → all: deal the next hand of the session.
    case nextHand(seed: UInt64, dealer: Seat, roundWind: Seat, seq: Int)
    /// Peer → host: my state diverged (or I missed commits) — send everything.
    case resyncRequest
    /// Host → one peer: authoritative recovery snapshot.
    case resync(SyncSnapshot)
    /// Host → all: this seat's player left; a bot plays it from now on.
    case seatDropped(seat: Seat, name: String)
    /// Host → all: the session is over (host quit, fatal error, …).
    case gameEnded(reason: String)
}
