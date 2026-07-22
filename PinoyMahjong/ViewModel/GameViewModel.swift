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
    func sync(_ state: GameState, selected: Tile?)
    /// Push view-only display concerns. Never carries authoritative game state.
    func updateDisplay(_ display: BoardDisplay)
}

/// The view-only display state the renderer needs: hand ordering, the
/// recent-discard marker, the human's just-drawn tile, the coach's suggested
/// tile, and the animation pace.
struct BoardDisplay: Equatable {
    var sortMode: HandSortMode
    var lastDiscard: DiscardRef?
    var drawnTile: Tile?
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

    var hasSavedSession: Bool {
        SessionStore.hasSession
    }

    /// Claim prompt shown to the human during a claim window.
    struct ClaimPrompt: Identifiable {
        let id = UUID()
        let discard: Tile
        let claims: [Claim]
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
    private(set) var selectedTile: Tile?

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
    private(set) var coachEnabled = UserDefaults.standard.bool(forKey: "coachEnabled")
    /// Current recommendation for the human's pending decision.
    private(set) var coachAdvice: CoachAdvice?
    /// One-time beginner tip accompanying the advice, when one is due.
    private(set) var coachTip: String?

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
    private(set) var lastDrawnTile: Tile?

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

    weak var renderer: (any BoardRenderer)?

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
    /// Seats played by remote humans, for the waiting indicator.
    private var remoteHumanSeats: Set<Seat> = []
    /// Transient banner: "<name> disconnected — a bot takes over".
    private(set) var disconnectNotice: String?
    private var disconnectNoticeExpiry: Task<Void, Never>?
    /// Peer: set when the host ends or drops the session; UI alerts and exits.
    private(set) var multiplayerEnded: String?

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
            controls[seat] = .bot(BotPlayer(
                aggressiveness: difficulty.botAggressiveness,
                skill: difficulty.botSkill
            ))
        }
        self.controls = controls
        SeatNames.configure(localSeat: localSeat, names: SeatNames.defaultNames(localSeat: localSeat))
    }

    // MARK: - Derived UI state

    var isHumanTurn: Bool {
        // `awaitingCommit` locks a peer's input between sending a proposal
        // and the host's answer; it is always false on solo/host.
        if case .readyToDiscard(let seat) = state?.phase { seat == localSeat && !awaitingCommit } else { false }
    }

    var humanCanDeclareWin: Bool {
        guard let state else { return false }
        return Reducer.legalActions(in: state, for: localSeat, rules: rules).contains(.declareWin)
    }

    var humanKangOptions: [Tile] {
        guard let state else { return [] }
        return Reducer.legalActions(in: state, for: localSeat, rules: rules).compactMap {
            if case .declareKang(let tile) = $0 { tile } else { nil }
        }
    }

    // MARK: - Game lifecycle

    private var handStarted = false
    /// True when the current hand was restored from disk — skip the deal
    /// animation and pick up exactly where play left off.
    private var resumedMidHand = false

    func startNewGame(seed: UInt64 = UInt64.random(in: .min ... .max)) {
        cancelLoop()
        teardownMultiplayer()
        localSeat = .east
        outcome = nil
        selectedTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = false
        outcomeRecorded = false
        markers = [0, 0, 0, 0]
        handsPlayed = 0
        dealPasses = 0
        lastSettledDiscard = nil
        discardLog = []
        lastDrawnTile = nil
        humanPendingClaim = nil
        claimLostNotice = nil
        clearCoach()
        sessionDifficulty = difficulty
        buildControls(for: sessionDifficulty)
        state = GameState.newGame(seed: seed, rules: rules)
        saveSession()
        beginPlayIfReady()
    }

    /// Deals the next hand of the session: máno keeps the deal on a win, the
    /// deal passes right on any loss, and (flagged simplification) the dealer
    /// keeps the deal on a drawn hand. Round wind advances every four passes.
    /// Host-only in multiplayer — peers wait for the `.nextHand` message.
    func startNextHand(seed: UInt64 = UInt64.random(in: .min ... .max)) {
        guard !isPeer else { return }
        guard let finished = state, case .finished(let result) = finished.phase else { return }
        cancelLoop()

        var dealer = finished.dealer
        if case .won(let winner, _, _) = result, winner != finished.dealer {
            dealer = finished.dealer.next
            dealPasses += 1
        }
        let winds: [Seat] = [.east, .south, .west, .north]
        let roundWind = winds[(dealPasses / 4) % 4]

        if case .host(let transport) = role {
            transport.broadcast(.nextHand(seed: seed, dealer: dealer, roundWind: roundWind, seq: netSeq))
            netSeq += 1
        }
        beginNextHand(seed: seed, dealer: dealer, roundWind: roundWind)
    }

    /// Per-hand reset + deal, shared by every path that starts a hand mid-
    /// session: solo/host `startNextHand` and the peer's `.nextHand` handler.
    private func beginNextHand(seed: UInt64, dealer: Seat, roundWind: Seat) {
        cancelLoop()
        outcome = nil
        selectedTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = false
        outcomeRecorded = false
        lastSettledDiscard = nil
        discardLog = []
        lastDrawnTile = nil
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
        guard let session = SessionStore.load() else { return }
        cancelLoop()
        teardownMultiplayer()
        localSeat = .east
        markers = session.markers
        handsPlayed = session.handsPlayed
        dealPasses = session.dealPasses
        selectedTile = nil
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
        lastDrawnTile = nil
        clearCoach()
        sessionDifficulty = session.difficulty
        buildControls(for: sessionDifficulty)
        state = session.game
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
                controls[seat] = .bot(BotPlayer(
                    aggressiveness: difficulty.botAggressiveness,
                    skill: difficulty.botSkill
                ))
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
        selectedTile = nil
        claimPrompt = nil
        handStarted = false
        resumedMidHand = false
        outcomeRecorded = false
        markers = [0, 0, 0, 0]
        handsPlayed = 0
        dealPasses = 0
        lastSettledDiscard = nil
        discardLog = []
        lastDrawnTile = nil
        humanPendingClaim = nil
        claimLostNotice = nil
        clearCoach()
        sessionDifficulty = difficulty
        state = GameState.newGame(seed: config.seed, rules: rules)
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
        disconnectNotice = nil
        multiplayerEnded = nil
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
        case .propose(let action, _):
            // Accept only the exact move the loop is waiting on: right peer,
            // right seat, and the engine must vet it. Anything else is stale
            // (a race with a bot takeover or a resync) — reject so the peer
            // unlocks its input.
            guard let state,
                  let seat = peerSeats[peerID],
                  let waiter = remoteWaiter, waiter.seat == seat,
                  GameRunner.actingSeat(in: state) == seat,
                  case .applied = Reducer.apply(action, to: state, rules: rules) else {
                transport?.send(.rejected(seq: netSeq, reason: "Illegal or stale move"), to: peerID)
                return
            }
            remoteWaiter = nil
            waiter.continuation.resume(returning: action)

        case .resyncRequest:
            sendResync(to: peerID)

        default:
            break
        }
    }

    private func handleNetAsPeer(_ message: NetMessage, from peerID: String) {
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
            controls[seat] = .bot(BotPlayer(
                aggressiveness: sessionDifficulty.botAggressiveness,
                skill: sessionDifficulty.botSkill
            ))
            remoteHumanSeats.remove(seat)
            showDisconnectNotice("\(name) disconnected — a bot takes over")

        case .gameEnded(let reason):
            multiplayerEnded = reason

        default:
            break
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
                multiplayerEnded = "The host disconnected."
            }

        case .host:
            guard let seat = peerSeats[peerID] else { return }
            peerSeats[peerID] = nil
            remoteHumanSeats.remove(seat)
            let name = SeatNames.name(for: seat)
            controls[seat] = .bot(BotPlayer(
                aggressiveness: sessionDifficulty.botAggressiveness,
                skill: sessionDifficulty.botSkill
            ))
            transport?.broadcast(.seatDropped(seat: seat, name: name))
            showDisconnectNotice("\(name) disconnected — a bot takes over")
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
                }
                awaitingCommit = false
                let applied = await applyAndAnimate(action)
                guard applied, let state, MessageCodec.checksum(of: state) == checksum else {
                    // Diverged (or the host is on a different page): stop
                    // applying and let the authoritative snapshot rebuild us.
                    applyQueue.removeAll()
                    requestResync()
                    break drain
                }
                if case .finished = state.phase {
                    recordOutcomeIfNeeded()
                }
            case .nextHand(let seed, let dealer, let roundWind):
                beginNextHand(seed: seed, dealer: dealer, roundWind: roundWind)
            }
        }
        applyTask = nil
        reactToState()
    }

    /// Peer-only: once the queue is drained, decide whether this device's
    /// player owes the table a move (their claim window slot, mostly — the
    /// discard turn is already driven reactively by `isHumanTurn`).
    private func reactToState() {
        guard isPeer, let state, applyQueue.isEmpty, !awaitingCommit else { return }
        if case .awaitingClaims(let discard, let by, _) = state.phase,
           GameRunner.actingSeat(in: state) == localSeat {
            let claims = Reducer.legalClaims(for: localSeat, discard: discard, by: by, state: state, rules: rules)
            if claims.isEmpty {
                proposeToHost(.respond(seat: localSeat, .pass))
            } else if claimPrompt == nil {
                claimPrompt = ClaimPrompt(discard: discard, claims: claims)
            }
        }
    }

    private func proposeToHost(_ action: Action) {
        guard case .peer(let transport) = role, let hostPeerID else { return }
        awaitingCommit = true
        transport.send(.propose(action: action, seq: commitLog.nextSeq), to: hostPeerID)
    }

    private func requestResync() {
        guard case .peer(let transport) = role, let hostPeerID, !resyncPending else { return }
        resyncPending = true
        transport.send(.resyncRequest, to: hostPeerID)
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
        resyncPending = false
        applyQueue.removeAll()
        commitLog.reset(nextSeq: snapshot.nextSeq)
        state = snapshot.state
        markers = snapshot.markers
        handsPlayed = snapshot.handsPlayed
        dealPasses = snapshot.dealPasses
        discardLog = snapshot.discardLog.map { DiscardRef(seat: $0.seat, index: $0.index) }
        lastSettledDiscard = snapshot.lastSettledDiscard.map { DiscardRef(seat: $0.seat, index: $0.index) }
        lastDrawnTile = nil
        selectedTile = nil
        claimPrompt = nil
        awaitingCommit = false
        handStarted = true
        // The snapshot's markers already include any finished-hand bookkeeping.
        if case .finished(let result) = snapshot.state.phase {
            outcomeRecorded = true
            outcome = result
        } else {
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
    }

    func quitToMenu() {
        if case .host(let transport) = role {
            // Best effort — peers also detect the session drop itself.
            transport.broadcast(.gameEnded(reason: "The host ended the game."))
        }
        cancelLoop()
        teardownMultiplayer()
        localSeat = .east
        state = nil
        outcome = nil
        selectedTile = nil
        claimPrompt = nil
        clearCoach()
    }

    private func cancelLoop() {
        loopTask?.cancel()
        loopTask = nil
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

    func toggleCoach() {
        coachEnabled.toggle()
        UserDefaults.standard.set(coachEnabled, forKey: "coachEnabled")
        if !coachEnabled {
            clearCoach()
        }
    }

    private var coachTask: Task<Void, Never>?

    private func clearCoach() {
        coachTask?.cancel()
        coachTask = nil
        coachAdvice = nil
        coachTip = nil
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
        coachAdvice = advice
        coachTip = dueTip(for: state, advice: advice)
        syncRenderer()
    }

    /// Serves each beginner tip exactly once, keyed in UserDefaults.
    private func dueTip(for state: GameState, advice: CoachAdvice?) -> String? {
        guard advice != nil else { return nil }
        let key: String
        if case .awaitingClaims = state.phase {
            key = "claims"
        } else if case .declareKang = advice?.move {
            key = "kang"
        } else {
            key = "goal"
        }
        var seen = UserDefaults.standard.stringArray(forKey: "coachTipsSeen") ?? []
        guard !seen.contains(key), let text = CoachPhrases.tips[key] else { return nil }
        seen.append(key)
        UserDefaults.standard.set(seen, forKey: "coachTipsSeen")
        return text
    }

    func tileTapped(_ tile: Tile) {
        guard isHumanTurn else { return }
        if selectedTile == tile {
            confirmDiscard()
        } else {
            selectedTile = tile
            syncRenderer()
        }
    }

    func confirmDiscard() {
        guard isHumanTurn, let tile = selectedTile, let state,
              Reducer.legalActions(in: state, for: localSeat, rules: rules).contains(.discard(tile)) else { return }
        selectedTile = nil
        discardHaptic += 1
        commitHumanAction(.discard(tile))
    }

    func declareWin() {
        guard humanCanDeclareWin else { return }
        selectedTile = nil
        commitHumanAction(.declareWin)
    }

    func declareKang(_ tile: Tile) {
        guard humanKangOptions.contains(tile) else { return }
        selectedTile = nil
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
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            guard let self else { return }
            await self.applyAndAnimate(action)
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

            case .awaitingClaims(let discard, let by, _):
                guard let responder = GameRunner.actingSeat(in: state) else { return }
                if responder == localSeat {
                    let claims = Reducer.legalClaims(for: localSeat, discard: discard, by: by, state: state, rules: rules)
                    if claims.isEmpty {
                        await applyAndAnimate(.respond(seat: localSeat, .pass))
                    } else {
                        // The prompt shows immediately; the coach's 🎓 mark
                        // pops in the moment its advice lands.
                        scheduleCoachAdvice()
                        let response = await promptHumanClaim(discard: discard, claims: claims)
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

    /// Host-only: suspend the loop until the peer playing `seat` proposes a
    /// valid action (resumed from `handleNetAsHost`). Returns nil when the
    /// seat's control changed under us (disconnect → bot takeover) or the
    /// loop is being cancelled — the caller just re-reads the state.
    private func remoteAction(for seat: Seat) async -> Action? {
        await withCheckedContinuation { continuation in
            remoteWaiter = (seat, continuation)
        }
    }

    /// Hand-end bookkeeping, run exactly once per hand no matter which path
    /// noticed the finish (the host/solo loop, or a peer applying commits).
    private func recordOutcomeIfNeeded() {
        guard let state, case .finished(let result) = state.phase else { return }
        if !outcomeRecorded {
            outcomeRecorded = true
            if case .won(let winner, let score, _) = result {
                markers[winner.rawValue] += score.markers
            }
            handsPlayed += 1
            saveSession()
        }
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

    private func promptHumanClaim(discard: Tile, claims: [Claim]) async -> ClaimResponse {
        claimPrompt = ClaimPrompt(discard: discard, claims: claims)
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
        guard let old = state else { return false }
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
        if case .host(let transport) = role {
            // Broadcast the moment the state commits — the pacing delay above
            // already ran, so peers replay at the host's rhythm.
            transport.broadcast(.commit(action: action, seq: netSeq, checksum: MessageCodec.checksum(of: new)))
            netSeq += 1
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
            case .drew(let seat, let tile) where seat == localSeat:
                lastDrawnTile = tile
            case .discarded(let seat, _) where seat == localSeat:
                lastDrawnTile = nil
            case .meldExposed(let seat, let meld):
                if seat == localSeat {
                    // A claim grants the turn without a draw; drop any stale
                    // value so no old tile renders separated. The human's own
                    // claim also just succeeded.
                    lastDrawnTile = nil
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
            case .discardSettled:
                // Nobody claimed — a pending human claim can't reach here, but
                // clear defensively.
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
        switch coachAdvice?.move {
        case .discard(let tile), .declareKang(let tile): tile
        default: nil
        }
    }

    private var boardDisplay: BoardDisplay {
        BoardDisplay(
            sortMode: sortMode,
            lastDiscard: lastSettledDiscard,
            drawnTile: lastDrawnTile,
            coachTile: coachSuggestedTile,
            speed: speed
        )
    }

    func syncRenderer() {
        guard let state else { return }
        renderer?.updateDisplay(boardDisplay)
        renderer?.sync(state, selected: selectedTile)
    }
}
