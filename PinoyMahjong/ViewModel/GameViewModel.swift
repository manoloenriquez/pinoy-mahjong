import Foundation
import Observation
import MahjongCore
import MahjongAI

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

@MainActor
@Observable
final class GameViewModel {
    let rules = RuleSet.standard
    /// The human always sits east (rendered at the bottom); the seeded dice
    /// roll still decides which seat deals.
    let humanSeat: Seat = .east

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

    private var bots: [Seat: BotPlayer] = [:]
    private var loopTask: Task<Void, Never>?

    init() {}

    /// Bots are game-scoped: rebuilt at every game start/resume from that
    /// game's difficulty, never swapped mid-game.
    private func buildBots(for difficulty: Difficulty) {
        var bots: [Seat: BotPlayer] = [:]
        for seat in Seat.allCases where seat != humanSeat {
            bots[seat] = BotPlayer(
                aggressiveness: difficulty.botAggressiveness,
                skill: difficulty.botSkill
            )
        }
        self.bots = bots
    }

    // MARK: - Derived UI state

    var isHumanTurn: Bool {
        if case .readyToDiscard(let seat) = state?.phase { seat == humanSeat } else { false }
    }

    var humanCanDeclareWin: Bool {
        guard let state else { return false }
        return Reducer.legalActions(in: state, for: humanSeat, rules: rules).contains(.declareWin)
    }

    var humanKangOptions: [Tile] {
        guard let state else { return [] }
        return Reducer.legalActions(in: state, for: humanSeat, rules: rules).compactMap {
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
        buildBots(for: sessionDifficulty)
        state = GameState.newGame(seed: seed, rules: rules)
        saveSession()
        beginPlayIfReady()
    }

    /// Deals the next hand of the session: máno keeps the deal on a win, the
    /// deal passes right on any loss, and (flagged simplification) the dealer
    /// keeps the deal on a drawn hand. Round wind advances every four passes.
    func startNextHand(seed: UInt64 = UInt64.random(in: .min ... .max)) {
        guard let finished = state, case .finished(let result) = finished.phase else { return }
        cancelLoop()

        var dealer = finished.dealer
        if case .won(let winner, _, _) = result, winner != finished.dealer {
            dealer = finished.dealer.next
            dealPasses += 1
        }
        let winds: [Seat] = [.east, .south, .west, .north]
        let roundWind = winds[(dealPasses / 4) % 4]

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
        clearCoach()
        state = GameState.newHand(seed: seed, dealer: dealer, roundWind: roundWind, rules: rules)
        saveSession()
        beginPlayIfReady()
    }

    /// Restores the saved session (if any) and continues the hand in place.
    func resumeSavedSession() {
        guard let session = SessionStore.load() else { return }
        cancelLoop()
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
        buildBots(for: sessionDifficulty)
        state = session.game
        if case .finished(let result) = session.game.phase {
            // Saved right at a hand boundary: reopen the result sheet.
            outcomeRecorded = true
            outcome = result
            handStarted = true
        }
        beginPlayIfReady()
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
            await self.advance()
        }
    }

    private func saveSession() {
        guard let state else { return }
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
        cancelLoop()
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
        guard coachEnabled, state != nil else {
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
        let seat = humanSeat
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
              Reducer.legalActions(in: state, for: humanSeat, rules: rules).contains(.discard(tile)) else { return }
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
        guard claimPrompt != nil, let continuation = claimContinuation else { return }
        if case .claim(let claim) = response {
            claimHaptic += 1
            humanPendingClaim = claim
        }
        clearCoach()
        claimPrompt = nil
        claimContinuation = nil
        continuation.resume(returning: response)
    }

    private func commitHumanAction(_ action: Action) {
        clearCoach()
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
            case .finished(let result):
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
                return

            case .readyToDraw:
                // Draws are automatic for everyone; a short beat keeps the
                // motion readable.
                await applyAndAnimate(.draw, delay: 0.25 * speed.multiplier)

            case .readyToDiscard(let seat):
                if seat == humanSeat {
                    scheduleCoachAdvice()
                    return
                }
                guard let action = await botDecision(for: seat) else { return }
                // Kept short: the discard spotlight hold supplies the reading
                // time, so long idle "thinking" here would compound into a
                // sluggish game.
                await applyAndAnimate(action, delay: .random(in: 0.25...0.45) * speed.multiplier)

            case .awaitingClaims(let discard, let by, _):
                guard let responder = GameRunner.actingSeat(in: state) else { return }
                if responder == humanSeat {
                    let claims = Reducer.legalClaims(for: humanSeat, discard: discard, by: by, state: state, rules: rules)
                    if claims.isEmpty {
                        await applyAndAnimate(.respond(seat: humanSeat, .pass))
                    } else {
                        // The prompt shows immediately; the coach's 🎓 mark
                        // pops in the moment its advice lands.
                        scheduleCoachAdvice()
                        let response = await promptHumanClaim(discard: discard, claims: claims)
                        await applyAndAnimate(.respond(seat: humanSeat, response))
                    }
                } else {
                    guard let action = await botDecision(for: responder) else { return }
                    await applyAndAnimate(action)
                }
            }
        }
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
        guard let state, let bot = bots[seat] else { return nil }
        let rules = rules
        return await Task.detached(priority: .userInitiated) {
            bot.decide(state: state, seat: seat, rules: rules)
        }.value
    }

    /// The single mutation point: everything goes through the engine, and the
    /// scene animates each committed (old → new) transition to completion
    /// before the loop advances.
    private func applyAndAnimate(_ action: Action, delay: Double = 0) async {
        guard let old = state else { return }
        guard case .applied(let new, let events) = Reducer.apply(action, to: old, rules: rules) else {
            assertionFailure("Engine rejected a vetted action: \(action)")
            return
        }
        if delay > 0 {
            try? await Task.sleep(for: .seconds(delay))
        }
        if Task.isCancelled { return }
        state = new
        // Discard-history display state: only a settled discard moves the
        // marker and enters the log. A claimed discard never settles, so the
        // previous marker stands (it's still the newest tile on the board).
        for event in events {
            switch event {
            case .discardSettled(_, let by):
                let ref = DiscardRef(seat: by, index: new[by].discards.count - 1)
                lastSettledDiscard = ref
                discardLog.append(ref)
            case .drew(let seat, let tile) where seat == humanSeat:
                lastDrawnTile = tile
            case .discarded(let seat, _) where seat == humanSeat:
                lastDrawnTile = nil
            case .meldExposed(let seat, let meld):
                if seat == humanSeat {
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
                if seat != humanSeat, let pending = humanPendingClaim {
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
        if case .discard = action, case .readyToDiscard(let seat) = old.phase, seat != humanSeat {
            discardHaptic += 1
        }
        renderer?.updateDisplay(boardDisplay)
        await renderer?.animate(from: old, to: new, events: events)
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
