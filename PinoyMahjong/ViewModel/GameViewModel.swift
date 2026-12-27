import Foundation
import Observation
import MahjongCore
import MahjongAI
import MahjongNet

/// What the SpriteKit scene must provide. Declared here (UI-framework-free)
/// so the view model never touches SpriteKit types.
@MainActor
protocol BoardRenderer: AnyObject {
    /// Animate the opening deal for a fresh hand.
    func presentDeal(_ state: GameState) async
    /// Animate the difference between two committed states.
    func animate(from old: GameState, to new: GameState, events: [GameEvent]) async
    /// Snap the board to match `state` (no animation), including the human's
    /// current tile selection.
    func sync(_ state: GameState, selected: HandTileSlot?)
    /// Push view-only display concerns. Never carries authoritative game state.
    func updateDisplay(_ display: BoardDisplay)
}

/// The view-only display state the renderer needs: hand ordering, the
/// recent-discard marker, the human's just-drawn tile, the coach's suggested
/// tile, and the animation pace.
struct BoardDisplay: Equatable {
    var sortMode: HandSortMode
    var lastDiscard: DiscardRef?
    var drawnTileIndex: Int?
    var coachTile: Tile?
    var speed: GameSpeed
}

/// Who acts for a seat. The engine treats all seats identically; this is the
/// app-side ownership map that routes each seat's decisions to the local
/// player's UI, a bot, or (in multiplayer) a remote device.
enum SeatControl {
    case localHuman
    case bot(BotPlayer)
    case remote(peerID: String)
}

@MainActor
@Observable
final class GameViewModel {
    let rules = RuleSet.standard
    /// The seat this device's player occupies (rendered at the bottom). East
    /// in solo games; the assigned seat in multiplayer. The seeded dice roll
    /// still decides which seat deals.
    private(set) var localSeat: Seat = .east

    private(set) var state: GameState?
    private(set) var outcome: Outcome?

    /// Accumulated markers per seat across hands this session.
    private(set) var markers: [Int] = [0, 0, 0, 0]
    private(set) var handsPlayed = 0
    private var dealPasses = 0
    /// Set once per hand when the outcome lands, so bookkeeping never runs twice.
    private var outcomeRecorded = false

    /// Whether the menu should offer Resume. Cached on purpose:
    /// `SessionStore.hasSession` decodes the file to prove it is resumable,
    /// and the menu reads this on every layout pass (twice per pass under
    /// ViewThatFits, and on every keystroke in the name field), so it is
    /// refreshed only at the points that can change the answer.
    private(set) var hasSavedSession = SessionStore.hasSession

    private func refreshSavedSessionFlag() {
        hasSavedSession = SessionStore.hasSession
    }

    /// Claim prompt shown to the human during a claim window.
    struct ClaimPrompt: Identifiable {
        enum Source: Equatable { case discard, addedKang }
        let id = UUID()
        let discard: Tile
        let claims: [Claim]
        let source: Source
        /// Who discarded / is upgrading — so the prompt can name them.
        let by: Seat
    }
    private(set) var claimPrompt: ClaimPrompt?
    private var claimContinuation: CheckedContinuation<ClaimResponse, Never>?

    /// The claim the human submitted in the open window. Held until the window
    /// resolves so a losing claim gets reported instead of failing silently —
    /// claim resolution is by priority (win > pung/kang > chow), and a bot's
    /// higher claim on the same tile is otherwise invisible to the player.
    private var humanPendingClaim: Claim?
    /// Transient toast: "Marlon's Pung beat your Chow".
    private(set) var claimLostNotice: String?
    private var claimNoticeExpiry: Task<Void, Never>?

    /// Tap-to-select: first tap lifts the tile, Discard (or a second tap on
    /// the same tile) commits.
    private(set) var selectedHandTile: HandTileSlot?
    var selectedTile: Tile? { selectedHandTile?.tile }

    /// Hand display order — a UI preference persisted in UserDefaults,
    /// deliberately outside GameState/SessionState.
    private(set) var sortMode: HandSortMode = {
        HandSortMode(rawValue: UserDefaults.standard.string(forKey: "handSortMode") ?? "") ?? .suit
    }()

    /// Menu-selected difficulty for the NEXT new game; the running game's own
    /// difficulty lives in `sessionDifficulty` (and in the save).
    private(set) var difficulty: Difficulty = {
        Difficulty(rawValue: UserDefaults.standard.string(forKey: "difficulty") ?? "") ?? .normal
    }()
    /// The active game's difficulty — locked at game start, restored on resume.
    private var sessionDifficulty: Difficulty = .normal

    /// Animation pace. UI preference, changeable mid-game.
    private(set) var speed: GameSpeed = {
        GameSpeed(rawValue: UserDefaults.standard.string(forKey: "gameSpeed") ?? "") ?? .normal
    }()

    /// The player's chosen display name — what other devices show at this
    /// player's seat in multiplayer. Blank falls back to the device name at
    /// the transport. Stored var (not a setter) so the menu TextField can bind
    /// two-way; the didSet caps length and persists. Trimming is deferred to
    /// point-of-use so a space typed mid-name isn't eaten. Mutating the
    /// property inside its own didSet does not re-trigger the observer.
    var playerName: String = UserDefaults.standard.string(forKey: "playerName") ?? "" {
        didSet {
            if playerName.count > 20 { playerName = String(playerName.prefix(20)) }
            UserDefaults.standard.set(playerName, forKey: "playerName")
        }
    }

    /// Beginner mode: the coach recommends moves and drops one-time tips.
    /// UI preference (UserDefaults), display-only, default off.
    private(set) var coachMode = CoachMode.load()
    var coachEnabled: Bool { coachMode != .off }
    /// Hints mode: the player tapped "Show me" for the current decision.
    /// Reset whenever new advice lands.
    private(set) var coachRevealed = false
    /// Whether the coach's specific pick (tile ring, 🎓 mark, headline) shows.
    var coachShowsPick: Bool { coachMode == .full || coachRevealed }
    /// Current recommendation for the human's pending decision.
    private(set) var coachAdvice: CoachAdvice?
    /// One-time beginner tip accompanying the advice, when one is due.
    private(set) var coachTip: String?
    /// The tip's key, held until a view reports the tip was actually shown
    /// (`coachTipShown`) — only then is it retired in UserDefaults.
    private var pendingTipKey: String?

    /// The newest settled discard on the board (the persistent marker).
    /// Display state reconstructed from events, never part of GameState. When
    /// the newest discard is claimed instead of settling, the previous settled
    /// discard remains the newest on the board and keeps the marker.
    private(set) var lastSettledDiscard: DiscardRef?

    /// Chronological refs into the per-seat rivers for the current hand. See
    /// SessionState.discardLog for why this ordering metadata must live
    /// app-side: global order is not derivable from GameState.
    private(set) var discardLog: [DiscardRef] = []

    /// The tile the human just drew, rendered apart from the sorted hand until
    /// the turn ends. Display state from events only — GameState doesn't mark
    /// which concealed tile arrived last — so it isn't persisted: after a
    /// mid-turn resume the hand renders fully merged (flagged simplification).
    private(set) var lastDrawnTileIndex: Int?

    /// Log rows resolved through GameState (newest first). Refs that no longer
    /// resolve are skipped defensively — content can never drift from engine
    /// truth because no tiles are stored app-side.
    var discardLogEntries: [(seat: Seat, tile: Tile)] {
        guard let state else { return [] }
        return discardLog.reversed().compactMap { ref in
            guard state[ref.seat].discards.indices.contains(ref.index) else { return nil }
            return (ref.seat, state[ref.seat].discards[ref.index])
        }
    }

    // Monotonic counters observed by SwiftUI `.sensoryFeedback`/sound triggers.
    private(set) var discardHaptic = 0
    private(set) var claimHaptic = 0
    private(set) var winHaptic = 0
    private(set) var drawTick = 0

    private(set) weak var renderer: (any BoardRenderer)?

    private var controls: [Seat: SeatControl] = [:]
    private var loopTask: Task<Void, Never>?

    // MARK: - Multiplayer state

    /// Which side of the wire this device is. Solo games have no wire at all;
    /// the host owns the canonical state and drives the loop; peers apply the
    /// host's commits and send proposals for their own seat.
    enum NetworkRole {
        case solo
        case host(any GameTransport)
        case peer(any GameTransport)
    }

    private var role: NetworkRole = .solo
    /// Host: which seat each connected peer plays.
    private var peerSeats: [String: Seat] = [:]
    /// Peer: the host's transport ID — the only peer whose messages count.
    private var hostPeerID: String?
    /// Host: the next commit sequence number to assign.
    private var netSeq = 0
    /// Peer: strict-order ingestion of the host's commits.
    private var commitLog = CommitLog()
    /// Peer: committed steps waiting to be applied (serially — animations
    /// pace the drain).
    private var applyQueue: [CommitLog.Entry] = []
    private var applyTask: Task<Void, Never>?
    /// Peer: input locks between sending a proposal and its commit/rejection.
    private var awaitingCommit = false
    /// Peer: a resync is already in flight; don't spam the host.
    private var resyncPending = false
    /// Host: the suspended advance() waiting on a remote seat's proposal.
    private var remoteWaiter: (seat: Seat, continuation: CheckedContinuation<Action?, Never>)?
    /// Host: one early proposal held until the loop reaches that seat's turn
    /// (the peer's input unlocks before the host's animation finishes).
    private var bufferedProposal: (peerID: String, seat: Seat, action: Action, seq: Int)?
    /// Host: the newest sequenced step, exactly as broadcast. Sends are best
    /// effort, and a peer that misses one has no way to know: the host then
    /// waits for a move from a player who is looking at an older table. So
    /// the host repeats this until the next step replaces it. Peers that have
    /// it ignore the duplicate; one that doesn't applies it, or sees a gap
    /// and asks for a resync.
    private var lastStep: NetMessage?
    /// Host: peers not heard from yet, which may have missed `.start`.
    private var silentPeers: Set<String> = []
    private var hostHeartbeat: Task<Void, Never>?
    static let heartbeatSeconds: Double = 4
    /// Peer: liveness guard for the one-shot `awaitingCommit`/`resyncPending`
    /// flags — a silently dropped send must never freeze input forever.
    private var netWatchdog: Task<Void, Never>?
    /// Seats played by remote humans, for the waiting indicator.
    private var remoteHumanSeats: Set<Seat> = []
    /// Transient banner: "<name> disconnected — a bot takes over".
    private(set) var disconnectNotice: String?
    private var disconnectNoticeExpiry: Task<Void, Never>?
    /// Peer: set when the host ends or drops the session; UI alerts and exits.
    private(set) var multiplayerEnded: String?
    /// The table ended once the hand was already decided, so the result sheet
    /// (up, or about to be) carries the news. Otherwise an alert does. One or
    /// the other: iOS can't present an alert from underneath a sheet.
    private var endedWithResult = false
    var showsResultSheet: Bool { outcome != nil && (multiplayerEnded == nil || endedWithResult) }
    var showsEndedAlert: Bool { multiplayerEnded != nil && !endedWithResult }

    private func endMultiplayer(reason: String) {
        // The first reason wins: a host that quits says so and then also
        // drops the connection.
        guard multiplayerEnded == nil else { return }
        multiplayerEnded = reason
        // While a resync is pending the finish is unverified, and with the
        // host gone it always will be: no sheet is coming.
        endedWithResult = if case .finished = state?.phase { !resyncPending } else { false }
    }

    var isMultiplayer: Bool {
        if case .solo = role { false } else { true }
    }

    var isPeer: Bool {
        if case .peer = role { true } else { false }
    }

    var isHost: Bool {
        if case .host = role { true } else { false }
    }

    private var transport: (any GameTransport)? {
        switch role {
        case .solo: nil
        case .host(let transport), .peer(let transport): transport
        }
    }

    /// The remote human the table is currently waiting on, if any — bots and
    /// the local player never show here.
    var waitingOnName: String? {
        guard isMultiplayer, let state, let seat = GameRunner.actingSeat(in: state),
              remoteHumanSeats.contains(seat) else { return nil }
        return SeatNames.name(for: seat)
    }

    init() {}

    /// Controls are game-scoped: rebuilt at every game start/resume, never
    /// swapped mid-game (except a disconnect converting a remote seat to a
    /// bot). Solo arrangement: the local player at `localSeat`, bots at that
    /// game's difficulty everywhere else.
    private func buildControls(for difficulty: Difficulty) {
        var controls: [Seat: SeatControl] = [localSeat: .localHuman]
        for seat in Seat.allCases where seat != localSeat {
            controls[seat] = .bot(difficulty.makeBot())
        }
        self.controls = controls
        SeatNames.configure(localSeat: localSeat, names: SeatNames.defaultNames(localSeat: localSeat))
    }

    // MARK: - Derived UI state

    /// Solo/host input lock: set the moment the local player commits a move,
    /// cleared once the engine has applied it (or the attempt failed or was
    /// cancelled). Without it a second tap that lands before the commit task
    /// starts would still see the old phase and replace the first move.
    private(set) var humanActionInFlight = false

    var isHumanTurn: Bool {
        // `awaitingCommit` locks a peer's input between sending a proposal
        // and the host's answer; it is always false on solo/host.
        guard !humanActionInFlight else { return false }
        if case .readyToDiscard(let seat) = state?.phase { return seat == localSeat && !awaitingCommit } else { return false }
    }

    var humanCanDeclareWin: Bool {
        // `!awaitingCommit` matches isHumanTurn: a peer's proposal in flight
        // locks all inputs, or a double-tap turns into a spurious resync.
        guard let state, !awaitingCommit, !humanActionInFlight else { return false }
        return Reducer.legalActions(in: state, for: localSeat, rules: rules).contains(.declareWin)
    }

    var humanKangOptions: [Tile] {
        guard let state, !awaitingCommit, !humanActionInFlight else { return [] }
        return Reducer.legalActions(in: state, for: localSeat, rules: rules).compactMap {
            if case .declareKang(let tile) = $0 { tile } else { nil }
        }
    }

    // MARK: - Game lifecycle

    private var handStarted = false
    /// True when the current hand was restored from disk — skip the deal
    /// animation and pick up exactly where play left off.
    private var resumedMidHand = false

    /// Installs the board renderer and performs the one initial presentation
    /// appropriate for the current state. A fresh hand gets the deal; a
    /// restored or already-running hand gets one static sync. Repeated
    /// SwiftUI appearances of the same SpriteKit scene are a no-op.
    func attachRenderer(_ renderer: any BoardRenderer) {
        if let current = self.renderer, current === renderer {
            return
        }
        self.renderer = renderer
        if handStarted {
            syncRenderer()
        } else {
            beginPlayIfReady()
        }
    }

    func startNewGame(seed: UInt64 = UInt64.random(in: .min ... .max)) {
        PerformanceTrace.beginStartup(.newGame)
        cancelLoop()
        teardownMultiplayer()
        localSeat = .east
        outcome = nil
        selectedHandTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = false
        outcomeRecorded = false
        markers = [0, 0, 0, 0]
        handsPlayed = 0
        dealPasses = 0
        lastSettledDiscard = nil
        discardLog = []
        lastDrawnTileIndex = nil
        humanPendingClaim = nil
        claimLostNotice = nil
        clearCoach()
        sessionDifficulty = difficulty
        buildControls(for: sessionDifficulty)
        state = PerformanceTrace.measure("Game Creation") {
            GameState.newGame(seed: seed, rules: rules)
        }
        saveSession()
        beginPlayIfReady()
    }

    /// Deals the next hand of the session. Dealer retention and round-wind
    /// rotation are engine policy (`HandRotation`), not decided here.
    /// Host-only in multiplayer — peers wait for the `.nextHand` message.
    func startNextHand(seed: UInt64 = UInt64.random(in: .min ... .max)) {
        guard !isPeer else { return }
        guard let finished = state, case .finished(let result) = finished.phase else { return }
        cancelLoop()

        let rotation = HandRotation.next(after: result, dealer: finished.dealer, dealPasses: dealPasses)
        dealPasses = rotation.dealPasses
        let dealer = rotation.dealer
        let roundWind = rotation.roundWind

        if case .host(let transport) = role {
            broadcastStep(.nextHand(seed: seed, dealer: dealer, roundWind: roundWind, seq: netSeq), over: transport)
            netSeq += 1
        }
        beginNextHand(seed: seed, dealer: dealer, roundWind: roundWind)
    }

    /// Per-hand reset + deal, shared by every path that starts a hand mid-
    /// session: solo/host `startNextHand` and the peer's `.nextHand` handler.
    private func beginNextHand(seed: UInt64, dealer: Seat, roundWind: Seat) {
        cancelLoop()
        outcome = nil
        selectedHandTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = false
        outcomeRecorded = false
        lastSettledDiscard = nil
        discardLog = []
        lastDrawnTileIndex = nil
        humanPendingClaim = nil
        claimLostNotice = nil
        awaitingCommit = false
        clearCoach()
        state = GameState.newHand(seed: seed, dealer: dealer, roundWind: roundWind, rules: rules)
        saveSession()
        beginPlayIfReady()
    }

    /// Restores the saved session (if any) and continues the hand in place.
    func resumeSavedSession() {
        PerformanceTrace.beginStartup(.resume)
        guard let session = SessionStore.load() else {
            // Unreadable file: the store has already deleted it.
            hasSavedSession = false
            PerformanceTrace.cancelStartup()
            return
        }
        cancelLoop()
        teardownMultiplayer()
        localSeat = .east
        markers = session.markers
        handsPlayed = session.handsPlayed
        dealPasses = session.dealPasses
        selectedHandTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = true
        outcomeRecorded = false
        if session.discardLog.isEmpty {
            // Save predates the discard log (or the hand had no discards):
            // rebuild grouped by seat river. Chronological interleaving is
            // unknowable here — flagged fallback; content is still exact.
            discardLog = Seat.allCases.flatMap { seat in
                session.game[seat].discards.indices.map { DiscardRef(seat: seat, index: $0) }
            }
            lastSettledDiscard = nil
        } else {
            discardLog = session.discardLog
            lastSettledDiscard = session.discardLog.last
        }
        lastDrawnTileIndex = nil
        clearCoach()
        sessionDifficulty = session.difficulty
        buildControls(for: sessionDifficulty)
        state = session.game
        humanPendingClaim = submittedClaim(in: session.game)
        claimLostNotice = nil
        if case .finished(let result) = session.game.phase {
            // Saved right at a hand boundary: reopen the result sheet.
            outcomeRecorded = true
            outcome = result
            handStarted = true
        }
        beginPlayIfReady()
    }

    // MARK: - Multiplayer lifecycle

    /// Entry point for a networked game — the lobby hands the transport over
    /// with the agreed configuration. Every device (host and peers) builds
    /// the identical opening state from the shared seed.
    func startMultiplayerGame(config: GameConfig, transport: any GameTransport, isHost: Bool) {
        // Ghost-east guard: never enter a table this device isn't seated at.
        // Without it, an unseated joiner (rejected-but-still-connected, or a
        // start racing its hello) would keep the default `.east` localSeat —
        // the HOST's seat — and render the host's concealed hand as its own.
        // The lobby also guards this; here is the last line of defense.
        if !isHost {
            let seated = config.seats.values.contains {
                if case .peer(let id, _) = $0 { id == transport.localPeerID } else { false }
            }
            guard seated else {
                transport.disconnect()
                return
            }
        }
        cancelLoop()
        teardownMultiplayer()

        let difficulty = Difficulty(rawValue: config.difficultyRaw) ?? .normal
        var controls: [Seat: SeatControl] = [:]
        var names: [Seat: String] = [:]
        for (seat, assignment) in config.seats {
            switch assignment {
            case .peer(let id, let name):
                if id == transport.localPeerID {
                    localSeat = seat
                    controls[seat] = .localHuman
                    names[seat] = "You"
                } else {
                    controls[seat] = .remote(peerID: id)
                    names[seat] = name
                    peerSeats[id] = seat
                    remoteHumanSeats.insert(seat)
                }
            case .bot(let name):
                controls[seat] = .bot(difficulty.makeBot())
                names[seat] = name
            }
        }
        self.controls = controls
        SeatNames.configure(localSeat: localSeat, names: names)
        if !isHost, case .peer(let hostID, _) = config.seats[.east] {
            // The host always seats itself east in the lobby.
            hostPeerID = hostID
        }
        role = isHost ? .host(transport) : .peer(transport)
        transport.onMessage = { [weak self] peerID, message in
            self?.handleNet(message, from: peerID)
        }
        transport.onPeerChange = { [weak self] peerID, connected in
            guard !connected else { return }
            self?.handlePeerDisconnect(peerID)
        }

        // Session reset — mirrors startNewGame, minus persistence (multiplayer
        // games are never saved; the guard in saveSession protects any
        // existing solo save from being clobbered).
        outcome = nil
        selectedHandTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = false
        outcomeRecorded = false
        markers = [0, 0, 0, 0]
        handsPlayed = 0
        dealPasses = 0
        lastSettledDiscard = nil
        discardLog = []
        lastDrawnTileIndex = nil
        humanPendingClaim = nil
        claimLostNotice = nil
        clearCoach()
        sessionDifficulty = difficulty
        state = GameState.newGame(seed: config.seed, rules: rules)
        if isHost { startHostHeartbeat(config: config, transport: transport) }
        beginPlayIfReady()
    }

    /// Back to a clean solo posture. Safe to call when already solo.
    private func teardownMultiplayer() {
        transport?.disconnect()
        role = .solo
        peerSeats = [:]
        hostPeerID = nil
        remoteHumanSeats = []
        netSeq = 0
        commitLog = CommitLog()
        applyTask?.cancel()
        applyTask = nil
        applyQueue = []
        awaitingCommit = false
        resyncPending = false
        bufferedProposal = nil
        netWatchdog?.cancel()
        netWatchdog = nil
        disconnectNotice = nil
        multiplayerEnded = nil
        endedWithResult = false
        hostHeartbeat?.cancel()
        hostHeartbeat = nil
        lastStep = nil
        silentPeers = []
    }

    // MARK: - Multiplayer message handling

    private func handleNet(_ message: NetMessage, from peerID: String) {
        switch role {
        case .solo:
            break
        case .host:
            handleNetAsHost(message, from: peerID)
        case .peer:
            handleNetAsPeer(message, from: peerID)
        }
    }

    private func handleNetAsHost(_ message: NetMessage, from peerID: String) {
        switch message {
        case .propose(let action, let seq):
            silentPeers.remove(peerID)
            func reject() {
                transport?.send(.rejected(seq: netSeq, reason: "Illegal or stale move"), to: peerID)
            }
            // The engine's claim handler takes the seat from the ACTION
            // payload, so bind it to the proposing peer's own seat — one
            // client must never answer for another.
            guard let state, let seat = peerSeats[peerID] else {
                reject()
                return
            }
            if case .respond(let actionSeat, _) = action, actionSeat != seat {
                reject()
                return
            }
            // `seq` names the position this move answers. Without the check a
            // delayed Pass could answer a later claim window.
            guard seq == netSeq, GameRunner.actingSeat(in: state) == seat,
                  case .applied = Reducer.apply(action, to: state, rules: rules) else {
                reject()
                return
            }
            if let waiter = remoteWaiter, waiter.seat == seat {
                remoteWaiter = nil
                waiter.continuation.resume(returning: action)
            } else {
                // The waiter installs only after the host finishes animating
                // the previous commit, but the peer's input unlocks when its
                // own animation STARTS — a quick move legitimately arrives
                // early. Hold it for `remoteAction` instead of rejecting a
                // legal move into a gratuitous resync.
                bufferedProposal = (peerID: peerID, seat: seat, action: action, seq: seq)
            }

        case .resyncRequest:
            silentPeers.remove(peerID)
            sendResync(to: peerID)

        default:
            break
        }
    }

    private func handleNetAsPeer(_ message: NetMessage, from peerID: String) {
        // Data and disconnects arrive on separate callbacks, so a snapshot can
        // land after the table closed and wipe the result that says so.
        guard multiplayerEnded == nil else { return }
        guard peerID == hostPeerID else { return }
        switch message {
        case .commit(let action, let seq, let checksum):
            ingest(CommitLog.Entry(seq: seq, step: .action(action, checksum: checksum)))

        case .nextHand(let seed, let dealer, let roundWind, let seq):
            ingest(CommitLog.Entry(seq: seq, step: .nextHand(seed: seed, dealer: dealer, roundWind: roundWind)))

        case .rejected:
            // Usually a race (our claim lost to a disconnect-takeover bot).
            // Unlock input; a resync brings us back in step if we diverged.
            awaitingCommit = false
            requestResync()

        case .resync(let snapshot):
            applySnapshot(snapshot)

        case .seatDropped(let seat, let name):
            controls[seat] = .bot(sessionDifficulty.makeBot())
            remoteHumanSeats.remove(seat)
            showDisconnectNotice("\(name) left — a bot plays their seat")

        case .gameEnded(let reason):
            endMultiplayer(reason: reason)

        default:
            break
        }
    }

    private func broadcastStep(_ step: NetMessage, over transport: any GameTransport) {
        lastStep = step
        transport.broadcast(step)
    }

    private func startHostHeartbeat(config: GameConfig, transport: any GameTransport) {
        silentPeers = Set(peerSeats.keys)
        hostHeartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.heartbeatSeconds))
                guard !Task.isCancelled, let self else { return }
                for peerID in self.silentPeers {
                    transport.send(.start(config), to: peerID)
                }
                if let step = self.lastStep {
                    transport.broadcast(step)
                }
            }
        }
    }

    private func handlePeerDisconnect(_ peerID: String) {
        switch role {
        case .solo:
            break

        case .peer:
            // All session members see each other; only losing the HOST ends
            // the game (fellow peers dropping is the host's problem).
            if peerID == hostPeerID {
                // The host always sits East.
                endMultiplayer(reason: "Lost connection to \(SeatNames.name(for: .east))'s table. Nearby play can't continue without the host.")
            }

        case .host:
            guard let seat = peerSeats[peerID] else { return }
            peerSeats[peerID] = nil
            silentPeers.remove(peerID)
            remoteHumanSeats.remove(seat)
            if bufferedProposal?.peerID == peerID {
                bufferedProposal = nil
            }
            let name = SeatNames.name(for: seat)
            controls[seat] = .bot(sessionDifficulty.makeBot())
            transport?.broadcast(.seatDropped(seat: seat, name: name))
            showDisconnectNotice("\(name) left — a bot plays their seat")
            // If the loop is suspended waiting on that player, wake it — it
            // re-reads the controls and lets the bot act.
            if let waiter = remoteWaiter, waiter.seat == seat {
                remoteWaiter = nil
                waiter.continuation.resume(returning: nil)
            }
        }
    }

    // MARK: - Peer commit application

    private func ingest(_ entry: CommitLog.Entry) {
        switch commitLog.ingest(entry) {
        case .ready(let entries):
            applyQueue.append(contentsOf: entries)
            drainIfIdle()
        case .buffered:
            // The transport is ordered, so a hole means a commit was lost.
            requestResync()
        case .duplicate:
            break
        }
    }

    private func drainIfIdle() {
        guard applyTask == nil else { return }
        applyTask = Task { [weak self] in
            await self?.drainApplyQueue()
        }
    }

    private func drainApplyQueue() async {
        drain: while !applyQueue.isEmpty, !Task.isCancelled {
            let entry = applyQueue.removeFirst()
            switch entry.step {
            case .action(let action, let checksum):
                // Never animate a commit over the opening deal.
                if let dealTask = loopTask {
                    await dealTask.value
                    // A snapshot replaced the queue while we waited.
                    guard !Task.isCancelled else { return }
                }
                awaitingCommit = false
                let applied = await applyAndAnimate(action)
                guard !Task.isCancelled else { return }
                guard applied, let state, MessageCodec.checksum(of: state) == checksum else {
                    // Diverged (or the host is on a different page): stop
                    // applying and let the authoritative snapshot rebuild us.
                    applyQueue.removeAll()
                    // No host left to repair us, so no result sheet either.
                    endedWithResult = false
                    requestResync()
                    break drain
                }
                if case .finished = state.phase {
                    recordOutcomeIfNeeded()
                }
            case .nextHand(let seed, let dealer, let roundWind):
                // A hand dealt just before the table closed would clear the
                // result that carries the news.
                guard multiplayerEnded == nil else {
                    applyQueue.removeAll()
                    break drain
                }
                beginNextHand(seed: seed, dealer: dealer, roundWind: roundWind)
            }
        }
        // A cancelled drain (snapshot landed mid-animation) must not touch
        // ownership: a successor drain may already be running.
        guard !Task.isCancelled else { return }
        applyTask = nil
        reactToState()
    }

    /// Peer-only: once the queue is drained, decide whether this device's
    /// player owes the table a move (their claim window slot, mostly — the
    /// discard turn is already driven reactively by `isHumanTurn`).
    private func reactToState() {
        guard isPeer, let state, applyQueue.isEmpty, !awaitingCommit else { return }
        if let pending = pendingClaim(in: state),
           GameRunner.actingSeat(in: state) == localSeat {
            let claims = responseClaims(in: state, tile: pending.tile, by: pending.by)
            if claims.isEmpty {
                proposeToHost(.respond(seat: localSeat, .pass))
            } else if claimPrompt == nil {
                claimPrompt = ClaimPrompt(discard: pending.tile, claims: claims, source: pending.source, by: pending.by)
            }
        }
    }

    private func proposeToHost(_ action: Action) {
        guard case .peer(let transport) = role, let hostPeerID else { return }
        awaitingCommit = true
        transport.send(.propose(action: action, seq: commitLog.nextSeq), to: hostPeerID)
        armNetWatchdog()
    }

    private func requestResync() {
        guard case .peer(let transport) = role, let hostPeerID, !resyncPending else { return }
        resyncPending = true
        transport.send(.resyncRequest, to: hostPeerID)
        armNetWatchdog()
    }

    /// The transport's sends are best-effort (a momentary `connectedPeers`
    /// flap drops them silently), and `awaitingCommit`/`resyncPending` are
    /// one-shot flags cleared only by a reply. If no reply lands in time,
    /// clear them and ask for a fresh snapshot rather than freezing input
    /// forever; re-arm to guard the retry itself.
    private func armNetWatchdog() {
        netWatchdog?.cancel()
        netWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, self.isPeer else { return }
            if self.awaitingCommit || self.resyncPending {
                self.awaitingCommit = false
                self.resyncPending = false
                self.requestResync()
            }
        }
    }

    private func sendResync(to peerID: String) {
        guard let state else { return }
        transport?.send(.resync(SyncSnapshot(
            state: state,
            nextSeq: netSeq,
            discardLog: discardLog.map { NetDiscardRef(seat: $0.seat, index: $0.index) },
            lastSettledDiscard: lastSettledDiscard.map { NetDiscardRef(seat: $0.seat, index: $0.index) },
            markers: markers,
            handsPlayed: handsPlayed,
            dealPasses: dealPasses
        )), to: peerID)
    }

    private func applySnapshot(_ snapshot: SyncSnapshot) {
        // Kill any in-flight apply/deal task first: its suspended frame would
        // otherwise resume over the snapshot state, fail the checksum
        // comparison, and trigger a second, spurious resync round-trip.
        applyTask?.cancel()
        applyTask = nil
        loopTask?.cancel()
        loopTask = nil
        resyncPending = false
        applyQueue.removeAll()
        commitLog.reset(nextSeq: snapshot.nextSeq)
        state = snapshot.state
        humanPendingClaim = submittedClaim(in: snapshot.state)
        markers = snapshot.markers
        handsPlayed = snapshot.handsPlayed
        dealPasses = snapshot.dealPasses
        discardLog = snapshot.discardLog.map { DiscardRef(seat: $0.seat, index: $0.index) }
        lastSettledDiscard = snapshot.lastSettledDiscard.map { DiscardRef(seat: $0.seat, index: $0.index) }
        lastDrawnTileIndex = nil
        selectedHandTile = nil
        claimPrompt = nil
        awaitingCommit = false
        handStarted = true
        // The snapshot's markers already include any finished-hand bookkeeping
        // (the host books before its win animation). For an unfinished state,
        // clear the flag — this device may have wrongly booked a diverged
        // finish just before requesting this resync.
        if case .finished(let result) = snapshot.state.phase {
            outcomeRecorded = true
            outcome = result
        } else {
            outcomeRecorded = false
            outcome = nil
        }
        syncRenderer()
        reactToState()
    }

    private func showDisconnectNotice(_ text: String) {
        disconnectNotice = text
        disconnectNoticeExpiry?.cancel()
        disconnectNoticeExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.disconnectNotice = nil
        }
    }

    /// Kicks off the opening deal + turn loop once the renderer is attached.
    /// Called from the game starters and again when the board view appears, so
    /// the deal animation is never lost to a wiring race.
    func beginPlayIfReady() {
        guard !handStarted, renderer != nil, let state else { return }
        handStarted = true
        let animateDeal = !resumedMidHand
        loopTask = Task { [weak self] in
            guard let self else { return }
            if animateDeal {
                self.renderer?.updateDisplay(self.boardDisplay)
                await self.renderer?.presentDeal(state)
                // Replaced mid-deal (a move, a snapshot, quitting): whoever
                // cancelled this task owns the table now.
                guard !Task.isCancelled else { return }
            } else {
                self.syncRenderer()
            }
            if self.isPeer {
                // Peers never drive the loop — they apply the host's commits
                // (already queuing behind this deal animation) and react.
                self.reactToState()
            } else {
                await self.advance()
            }
        }
    }

    private func saveSession() {
        // Multiplayer games are never persisted — this also protects an
        // existing solo save from being clobbered mid-network-game.
        guard case .solo = role, let state else { return }
        SessionStore.save(SessionState(
            game: state,
            markers: markers,
            handsPlayed: handsPlayed,
            dealPasses: dealPasses,
            discardLog: discardLog,
            difficulty: sessionDifficulty
        ))
        hasSavedSession = true
    }

    func quitToMenu(hostEndReason: String = "The host ended the game.") {
        if case .host(let transport) = role {
            // Best effort — peers also detect the session drop itself.
            transport.broadcast(.gameEnded(reason: hostEndReason))
        }
        cancelLoop()
        teardownMultiplayer()
        localSeat = .east
        state = nil
        outcome = nil
        selectedHandTile = nil
        claimPrompt = nil
        clearCoach()
        refreshSavedSessionFlag()
    }

    /// Backgrounding is a disconnect in multiplayer (FR-MP-12): iOS suspends
    /// the MultipeerConnectivity session anyway, so leave explicitly and
    /// cleanly — the host tells its peers, a peer's departure converts its
    /// seat to a bot — instead of letting the table find out by timeout.
    /// Solo games are saved after every committed action; nothing to do.
    func handleAppBackgrounded() {
        guard isMultiplayer else { return }
        quitToMenu(hostEndReason: "The host left the table.")
    }

    private func cancelLoop() {
        loopTask?.cancel()
        loopTask = nil
        humanActionInFlight = false
        claimContinuation?.resume(returning: .pass)
        claimContinuation = nil
        remoteWaiter?.continuation.resume(returning: nil)
        remoteWaiter = nil
    }

    // MARK: - Human input (from the scene and SwiftUI chrome)

    func cycleSortMode() {
        sortMode = sortMode.next
        UserDefaults.standard.set(sortMode.rawValue, forKey: "handSortMode")
        syncRenderer()
    }

    /// Menu-only: difficulty is locked while a game is in progress.
    func selectDifficulty(_ newValue: Difficulty) {
        guard state == nil else { return }
        difficulty = newValue
        UserDefaults.standard.set(newValue.rawValue, forKey: "difficulty")
    }

    func selectSpeed(_ newValue: GameSpeed) {
        speed = newValue
        UserDefaults.standard.set(newValue.rawValue, forKey: "gameSpeed")
        syncRenderer()
    }

    func cycleSpeed() {
        selectSpeed(speed.next)
    }

    func selectCoachMode(_ mode: CoachMode) {
        coachMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: CoachMode.storageKey)
        if mode == .off {
            clearCoach()
            syncRenderer() // drops the suggested-tile ring
        } else if state != nil {
            scheduleCoachAdvice()
        }
    }

    /// Hints mode: reveal the specific recommendation for this decision.
    func revealCoachPick() {
        guard coachMode == .hints, coachAdvice != nil else { return }
        coachRevealed = true
        syncRenderer()
    }

    private var coachTask: Task<Void, Never>?

    private func clearCoach() {
        coachTask?.cancel()
        coachTask = nil
        coachAdvice = nil
        coachRevealed = false
        coachTip = nil
        pendingTipKey = nil
    }

    /// Views call this the moment a tip renders. Retiring a tip here (not
    /// when it was computed) is what guarantees every beginner tip is seen
    /// exactly once — the claim-window tips, for instance, are computed while
    /// the full coach card is hidden and only render inside the claim prompt.
    func coachTipShown() {
        guard let key = pendingTipKey else { return }
        var seen = UserDefaults.standard.stringArray(forKey: "coachTipsSeen") ?? []
        if !seen.contains(key) {
            seen.append(key)
            UserDefaults.standard.set(seen, forKey: "coachTipsSeen")
        }
        pendingTipKey = nil
    }

    /// Forget which tips have been shown so they all appear again.
    func resetCoachTips() {
        UserDefaults.standard.removeObject(forKey: "coachTipsSeen")
    }

    /// Fire-and-forget advice computation: the turn and the claim prompt never
    /// wait on it — the panel and 🎓 marks pop in when the result lands
    /// (typically a few ms; worst measured ~50 ms).
    private func scheduleCoachAdvice() {
        coachTask?.cancel()
        // The coach sits out multiplayer games — advising one player against
        // the friends at the table is a design question punted past v1.
        guard coachEnabled, case .solo = role, state != nil else {
            clearCoach()
            return
        }
        coachTask = Task { [weak self] in
            await self?.refreshCoachAdvice()
        }
    }

    /// Recomputes the recommendation for the human's current decision. Pure
    /// and Sendable, so it runs off the main actor like bot decisions.
    private func refreshCoachAdvice() async {
        guard coachEnabled, let state else {
            clearCoach()
            return
        }
        let rules = rules
        let seat = localSeat
        let advice = await Task.detached(priority: .userInitiated) {
            Coach.advise(state: state, seat: seat, rules: rules)
        }.value
        guard !Task.isCancelled, self.state == state else { return }
        if advice != coachAdvice { coachRevealed = false }
        coachAdvice = advice
        if let tip = dueTip(for: state, advice: advice) {
            coachTip = tip.text
            pendingTipKey = tip.key
        } else {
            coachTip = nil
            pendingTipKey = nil
        }
        syncRenderer()
    }

    /// The beginner tip due for this decision, if its key hasn't been seen.
    /// Pure lookup — nothing is marked seen until `coachTipShown()`.
    private func dueTip(for state: GameState, advice: CoachAdvice?) -> (key: String, text: String)? {
        guard advice != nil else { return nil }
        let key: String
        if case .awaitingClaims = state.phase {
            key = "claims"
        } else if case .awaitingKangRob = state.phase {
            key = "kangrob"
        } else if case .declareKang = advice?.move {
            key = "kang"
        } else {
            key = "goal"
        }
        let seen = UserDefaults.standard.stringArray(forKey: "coachTipsSeen") ?? []
        guard !seen.contains(key), let text = CoachPhrases.tips[key] else { return nil }
        return (key, text)
    }

    /// The human hand in display order — the same slots the scene draws.
    var handSlots: [HandTileSlot] {
        guard let state else { return [] }
        return HandPresentation.slots(
            concealed: state[localSeat].concealed,
            drawnIndex: lastDrawnTileIndex,
            sortMode: sortMode
        )
    }

    /// Selection only — never discards. The accessibility overlay's
    /// adjustable "Your hand" element steps through slots with this;
    /// `tileTapped` keeps its tap-twice-to-discard semantics.
    func selectHandSlot(_ slot: HandTileSlot) {
        guard isHumanTurn, handSlots.contains(slot) else { return }
        selectedHandTile = slot
        syncRenderer()
    }

    func tileTapped(_ slot: HandTileSlot) {
        // The board can still be animating the previous hand; ignore taps on
        // tiles that have already left it.
        guard isHumanTurn, handSlots.contains(slot) else { return }
        if selectedHandTile == slot {
            confirmDiscard()
        } else {
            selectedHandTile = slot
            syncRenderer()
        }
    }

    /// Compatibility entry point for non-visual callers. The scene always
    /// supplies exact slot identity; tests and accessibility-style callers
    /// that only have a value select the first matching displayed slot.
    func tileTapped(_ tile: Tile) {
        guard let state else { return }
        let slots = HandPresentation.slots(
            concealed: state[localSeat].concealed,
            drawnIndex: lastDrawnTileIndex,
            sortMode: sortMode
        )
        guard let slot = slots.first(where: { $0.tile == tile }) else { return }
        tileTapped(slot)
    }

    func confirmDiscard() {
        guard isHumanTurn, let tile = selectedHandTile?.tile, let state,
              Reducer.legalActions(in: state, for: localSeat, rules: rules).contains(.discard(tile)) else { return }
        selectedHandTile = nil
        discardHaptic += 1
        commitHumanAction(.discard(tile))
    }

    func declareWin() {
        guard humanCanDeclareWin else { return }
        selectedHandTile = nil
        commitHumanAction(.declareWin)
    }

    func declareKang(_ tile: Tile) {
        guard humanKangOptions.contains(tile) else { return }
        selectedHandTile = nil
        claimHaptic += 1
        commitHumanAction(.declareKang(tile))
    }

    func respondToClaim(_ response: ClaimResponse) {
        // Solo/host answer the loop's suspended continuation; peers have no
        // loop — the prompt came from reactToState, the answer goes over the
        // wire as a normal proposal.
        guard claimPrompt != nil, isPeer || claimContinuation != nil else { return }
        if case .claim(let claim) = response {
            claimHaptic += 1
            humanPendingClaim = claim
        }
        clearCoach()
        claimPrompt = nil
        if isPeer {
            proposeToHost(.respond(seat: localSeat, response))
            return
        }
        guard let continuation = claimContinuation else { return }
        claimContinuation = nil
        continuation.resume(returning: response)
    }

    private func commitHumanAction(_ action: Action) {
        clearCoach()
        if isPeer {
            // Peers only propose; the move lands when the host's commit comes
            // back (input stays locked in between).
            proposeToHost(action)
            return
        }
        humanActionInFlight = true
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            guard let self else { return }
            let applied = await self.applyAndAnimate(action)
            // Cancelled: the lock now belongs to whoever replaced this task.
            guard !Task.isCancelled else { return }
            if !applied {
                // Rejected before committing: unlock, or the player could
                // never act again.
                self.humanActionInFlight = false
            }
            await self.advance()
        }
    }

    // MARK: - Turn loop

    /// Drives the game forward until it needs human input or the hand ends.
    private func advance() async {
        while !Task.isCancelled {
            guard let state else { return }
            switch state.phase {
            case .finished:
                recordOutcomeIfNeeded()
                return

            case .readyToDraw:
                // Draws are automatic for everyone — including remote seats:
                // the host paces the whole table and peers just replay the
                // commits. A short beat keeps the motion readable.
                await applyAndAnimate(.draw, delay: 0.25 * speed.multiplier)

            case .readyToDiscard(let seat):
                if seat == localSeat {
                    scheduleCoachAdvice()
                    return
                }
                if case .remote = controls[seat] {
                    guard let action = await remoteAction(for: seat) else { continue }
                    await applyAndAnimate(action)
                } else {
                    guard let action = await botDecision(for: seat) else { return }
                    // Kept short: the discard spotlight hold supplies the
                    // reading time, so long idle "thinking" here would
                    // compound into a sluggish game.
                    await applyAndAnimate(action, delay: .random(in: 0.25...0.45) * speed.multiplier)
                }

            case .awaitingClaims(let discard, let by, _),
                 .awaitingKangRob(let discard, let by, _):
                guard let responder = GameRunner.actingSeat(in: state) else { return }
                if responder == localSeat {
                    let claims = responseClaims(in: state, tile: discard, by: by)
                    if claims.isEmpty {
                        await applyAndAnimate(.respond(seat: localSeat, .pass))
                    } else {
                        // The prompt shows immediately; the coach's 🎓 mark
                        // pops in the moment its advice lands.
                        scheduleCoachAdvice()
                        let source: ClaimPrompt.Source = if case .awaitingKangRob = state.phase {
                            .addedKang
                        } else {
                            .discard
                        }
                        let response = await promptHumanClaim(discard: discard, claims: claims, source: source, by: by)
                        await applyAndAnimate(.respond(seat: localSeat, response))
                    }
                } else if case .remote = controls[responder] {
                    guard let action = await remoteAction(for: responder) else { continue }
                    await applyAndAnimate(action)
                } else {
                    guard let action = await botDecision(for: responder) else { return }
                    await applyAndAnimate(action)
                }
            }
        }
    }

    private func pendingClaim(in state: GameState) -> (tile: Tile, by: Seat, source: ClaimPrompt.Source)? {
        switch state.phase {
        case .awaitingClaims(let tile, let by, _): (tile, by, .discard)
        case .awaitingKangRob(let tile, let by, _): (tile, by, .addedKang)
        default: nil
        }
    }

    /// The claim this player already submitted in the open window, so a loss
    /// is still announced after a resume or a resync.
    private func submittedClaim(in state: GameState) -> Claim? {
        switch state.phase {
        case .awaitingClaims(_, _, let responses), .awaitingKangRob(_, _, let responses):
            if case .claim(let claim) = responses[localSeat] { claim } else { nil }
        default: nil
        }
    }

    private func responseClaims(in state: GameState, tile: Tile, by: Seat) -> [Claim] {
        if case .awaitingClaims = state.phase {
            return Reducer.legalClaims(
                for: localSeat,
                discard: tile,
                by: by,
                state: state,
                rules: rules
            )
        }
        return Reducer.legalActions(in: state, for: localSeat, rules: rules).compactMap {
            if case .respond(_, .claim(let claim)) = $0 { claim } else { nil }
        }
    }

    /// Host-only: suspend the loop until the peer playing `seat` proposes a
    /// valid action (resumed from `handleNetAsHost`). Returns nil when the
    /// seat's control changed under us (disconnect → bot takeover) or the
    /// loop is being cancelled — the caller just re-reads the state.
    private func remoteAction(for seat: Seat) async -> Action? {
        // A fast peer may have proposed before this waiter existed — consume
        // the buffered move (re-vetted against the current state) first.
        if let buffered = bufferedProposal, buffered.seat == seat {
            bufferedProposal = nil
            if buffered.seq == netSeq, let state, GameRunner.actingSeat(in: state) == seat,
               case .applied = Reducer.apply(buffered.action, to: state, rules: rules) {
                return buffered.action
            }
        }
        return await withCheckedContinuation { continuation in
            remoteWaiter = (seat, continuation)
        }
    }

    /// Marker/hand-count bookkeeping only, run exactly once per hand. Split
    /// from the presentational part so the host can book the outcome the
    /// moment the hand-ending action commits — BEFORE the win animation
    /// await. A resync snapshot served during that animation must carry
    /// post-bookkeeping markers, or the peer inherits a stale scoreboard it
    /// can never correct (markers aren't part of GameState, so no checksum
    /// ever catches the divergence).
    private func bookOutcomeIfNeeded() {
        guard let state, case .finished(let result) = state.phase, !outcomeRecorded else { return }
        outcomeRecorded = true
        if case .won(let winner, let score, _) = result {
            markers[winner.rawValue] += score.markers
        }
        handsPlayed += 1
        saveSession()
    }

    /// Full hand-end handling: bookkeeping (idempotent) plus surfacing the
    /// result sheet — called after the win animation has played out.
    private func recordOutcomeIfNeeded() {
        guard let state, case .finished(let result) = state.phase else { return }
        bookOutcomeIfNeeded()
        outcome = result
        winHaptic += 1
    }

    private func name(of claim: Claim) -> String {
        switch claim {
        case .win: "Win"
        case .pung: "Pung"
        case .kang: "Kang"
        case .chow: "Chow"
        }
    }

    private func name(of kind: MeldKind) -> String {
        switch kind {
        case .pung: "Pung"
        case .chow: "Chow"
        case .kang: "Kang"
        }
    }

    private func showClaimLost(_ text: String) {
        claimLostNotice = text
        claimNoticeExpiry?.cancel()
        claimNoticeExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.claimLostNotice = nil
        }
    }

    private func promptHumanClaim(
        discard: Tile,
        claims: [Claim],
        source: ClaimPrompt.Source = .discard,
        by: Seat
    ) async -> ClaimResponse {
        claimPrompt = ClaimPrompt(discard: discard, claims: claims, source: source, by: by)
        return await withCheckedContinuation { continuation in
            claimContinuation = continuation
        }
    }

    /// Bot decisions are pure and Sendable — compute off the main actor.
    private func botDecision(for seat: Seat) async -> Action? {
        guard let state, case .bot(let bot) = controls[seat] else { return nil }
        let rules = rules
        return await Task.detached(priority: .userInitiated) {
            bot.decide(state: state, seat: seat, rules: rules)
        }.value
    }

    /// The single mutation point: everything goes through the engine, and the
    /// scene animates each committed (old → new) transition to completion
    /// before the loop advances. Returns false when the action didn't apply
    /// (engine rejection — only reachable on a desynced peer — or a
    /// cancellation racing the delay).
    @discardableResult
    private func applyAndAnimate(_ action: Action, delay: Double = 0) async -> Bool {
        guard !Task.isCancelled, let old = state else { return false }
        guard case .applied(let new, let events) = Reducer.apply(action, to: old, rules: rules) else {
            // Solo and host vet every action before applying, so a rejection
            // there is a programmer error. A peer can hit this after a
            // desync; the caller requests a resync.
            assert(isPeer, "Engine rejected a vetted action: \(action)")
            return false
        }
        if delay > 0 {
            try? await Task.sleep(for: .seconds(delay))
        }
        if Task.isCancelled { return false }
        state = new
        // The engine has the move; any further input reads the new phase.
        humanActionInFlight = false
        if case .host(let transport) = role {
            // Broadcast the moment the state commits — the pacing delay above
            // already ran, so peers replay at the host's rhythm.
            broadcastStep(.commit(action: action, seq: netSeq, checksum: MessageCodec.checksum(of: new)), over: transport)
            netSeq += 1
        }
        if case .finished = new.phase {
            // Book scoreboard changes now, before the (long) win animation —
            // any resync snapshot taken mid-animation must already include
            // them. The result sheet still waits for recordOutcomeIfNeeded.
            bookOutcomeIfNeeded()
        }
        // Discard-history display state: only a settled discard moves the
        // marker and enters the log. A claimed discard never settles, so the
        // previous marker stands (it's still the newest tile on the board).
        for event in events {
            switch event {
            case .discardSettled(_, let by):
                let ref = DiscardRef(seat: by, index: new[by].discards.count - 1)
                lastSettledDiscard = ref
                discardLog.append(ref)
            case .drew(let seat, _) where seat == localSeat:
                lastDrawnTileIndex = new[seat].concealed.indices.last
            case .discarded(let seat, _) where seat == localSeat:
                lastDrawnTileIndex = nil
            case .meldExposed(let seat, let meld):
                if seat == localSeat {
                    // A claim grants the turn without a draw; drop any stale
                    // value so no old tile renders separated. The human's own
                    // claim also just succeeded.
                    lastDrawnTileIndex = nil
                    humanPendingClaim = nil
                } else if let pending = humanPendingClaim {
                    showClaimLost("\(SeatNames.name(for: seat))'s \(name(of: meld.kind)) beat your \(name(of: pending))")
                    humanPendingClaim = nil
                }
            case .won(let seat, _):
                if seat != localSeat, let pending = humanPendingClaim {
                    showClaimLost("\(SeatNames.name(for: seat))'s Win beat your \(name(of: pending))")
                }
                humanPendingClaim = nil
            default:
                break
            }
        }
        saveSession()
        if events.contains(where: { if case .meldExposed = $0 { true } else { false } }) {
            claimHaptic += 1
        }
        if events.contains(where: { if case .drew = $0 { true } else { false } }) {
            drawTick += 1
        }
        if case .discard = action, case .readyToDiscard(let seat) = old.phase, seat != localSeat {
            discardHaptic += 1
        }
        renderer?.updateDisplay(boardDisplay)
        await renderer?.animate(from: old, to: new, events: events)
        return true
    }

    /// The hand tile the coach wants highlighted, when its advice names one.
    private var coachSuggestedTile: Tile? {
        guard coachShowsPick else { return nil }
        return switch coachAdvice?.move {
        case .discard(let tile), .declareKang(let tile): tile
        default: nil
        }
    }

    private var boardDisplay: BoardDisplay {
        BoardDisplay(
            sortMode: sortMode,
            lastDiscard: lastSettledDiscard,
            drawnTileIndex: lastDrawnTileIndex,
            coachTile: coachSuggestedTile,
            speed: speed
        )
    }

    func syncRenderer() {
        guard let state else { return }
        renderer?.updateDisplay(boardDisplay)
        renderer?.sync(state, selected: selectedHandTile)
    }
}
