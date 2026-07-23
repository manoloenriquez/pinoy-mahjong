import Foundation

public enum GameEvent: Codable, Sendable, Equatable {
    case drew(seat: Seat, tile: Tile)
    case flowerRevealed(seat: Seat)
    case discarded(seat: Seat, tile: Tile)
    case claimWindowOpened(discard: Tile, by: Seat)
    case kangRobWindowOpened(tile: Tile, by: Seat)
    case responded(seat: Seat)
    case meldExposed(seat: Seat, meld: Meld)
    case kangDeclared(seat: Seat, meld: Meld)
    case kangRobbed(tile: Tile, by: Seat, winner: Seat)
    case discardSettled(tile: Tile, by: Seat)
    case turnAdvanced(to: Seat)
    case won(by: Seat, score: Score)
    case wallExhausted
}

public enum StepResult: Sendable {
    case applied(GameState, events: [GameEvent])
    case rejected(reason: String)
}

public enum Reducer {

    /// The pure state-transition function. Validates `action` against the
    /// current phase, then returns the advanced state plus the events the UI
    /// should animate. Illegal actions are rejected without mutation.
    public static func apply(_ action: Action, to state: GameState, rules: RuleSet) -> StepResult {
        precondition(!rules.jokerEnabled, "Joker/wild tiles are out of scope for v1")
        switch state.phase {
        case .readyToDraw(let seat):
            return applyInDrawPhase(action, seat: seat, state: state, rules: rules)
        case .readyToDiscard(let seat):
            return applyInDiscardPhase(action, seat: seat, state: state, rules: rules)
        case .awaitingClaims(let discard, let by, let responses):
            return applyInClaimPhase(action, discard: discard, by: by, responses: responses, state: state, rules: rules)
        case .awaitingKangRob(let tile, let by, let responses):
            return applyInKangRobPhase(action, tile: tile, by: by, responses: responses, state: state, rules: rules)
        case .finished:
            return .rejected(reason: "Game is finished")
        }
    }

    /// Every action `seat` may legally take right now, per the engine — the
    /// single source of truth for the AI and the UI.
    public static func legalActions(in state: GameState, for seat: Seat, rules: RuleSet) -> [Action] {
        switch state.phase {
        case .readyToDraw(let current):
            return seat == current ? [.draw] : []

        case .readyToDiscard(let current):
            guard seat == current else { return [] }
            var actions: [Action] = []
            let player = state[seat]
            if WinDetector.decompose(concealed: player.concealed, melds: player.melds, rules: rules) != nil {
                actions.append(.declareWin)
            }
            for tile in kangCandidates(for: player) {
                actions.append(.declareKang(tile))
            }
            var seen = Set<Tile>()
            for tile in player.concealed.sorted() where seen.insert(tile).inserted {
                actions.append(.discard(tile))
            }
            return actions

        case .awaitingClaims(let discard, let by, let responses):
            guard seat != by, responses[seat] == nil else { return [] }
            var actions: [Action] = legalClaims(for: seat, discard: discard, by: by, state: state, rules: rules)
                .map { .respond(seat: seat, .claim($0)) }
            actions.append(.respond(seat: seat, .pass))
            return actions

        case .awaitingKangRob(let tile, let by, let responses):
            guard seat != by, responses[seat] == nil else { return [] }
            var actions: [Action] = []
            let player = state[seat]
            if WinDetector.decompose(
                concealed: player.concealed + [tile],
                melds: player.melds,
                rules: rules
            ) != nil {
                actions.append(.respond(seat: seat, .claim(.win)))
            }
            actions.append(.respond(seat: seat, .pass))
            return actions

        case .finished:
            return []
        }
    }

    /// Claims `seat` may legally make on the pending discard.
    public static func legalClaims(for seat: Seat, discard: Tile, by: Seat, state: GameState, rules: RuleSet) -> [Claim] {
        guard seat != by else { return [] }
        let player = state[seat]
        var claims: [Claim] = []

        if WinDetector.decompose(concealed: player.concealed + [discard], melds: player.melds, rules: rules) != nil {
            claims.append(.win)
        }

        let matching = player.concealed.count { $0 == discard }
        if matching >= 3 {
            claims.append(.kang)
        }
        if matching >= 2 {
            claims.append(.pung)
        }

        // Chow only off the left neighbor: the claimant must be the
        // discarder's in-turn successor.
        if seat == by.next, case .suited(let suit, let rank) = discard {
            let pairsAround: [(Int, Int)] = [(rank - 2, rank - 1), (rank - 1, rank + 1), (rank + 1, rank + 2)]
            for (a, b) in pairsAround where (1...9).contains(a) && (1...9).contains(b) {
                let ta = Tile.suited(suit, a)
                let tb = Tile.suited(suit, b)
                if player.concealed.contains(ta), player.concealed.contains(tb) {
                    claims.append(.chow(ta, tb))
                }
            }
        }

        return claims
    }

    // MARK: - Draw phase

    private static func applyInDrawPhase(_ action: Action, seat: Seat, state: GameState, rules: RuleSet) -> StepResult {
        guard action == .draw else {
            return .rejected(reason: "Only .draw is legal in .readyToDraw")
        }
        var state = state
        var events: [GameEvent] = []

        guard let tile = state.wall.drawFromHead() else {
            state.phase = .finished(.drawn)
            return .applied(state, events: [.wallExhausted])
        }

        guard let settled = settleFlowers(tile, seat: seat, state: &state, events: &events) else {
            // Wall ran dry mid-replacement: treat as an exhausted-wall draw.
            state.phase = .finished(.drawn)
            events.append(.wallExhausted)
            return .applied(state, events: events)
        }

        state[seat].concealed.append(settled)
        state.turn = seat
        state.phase = .readyToDiscard(seat: seat)
        state.lastTileFromWall = true
        events.append(.drew(seat: seat, tile: settled))
        return .applied(state, events: events)
    }

    /// Auto-replaces flowers: reveals each bonus tile, bumps the flower count,
    /// and redraws from the wall tail until a suited tile arrives. Returns nil
    /// if the wall runs out mid-replacement.
    private static func settleFlowers(_ tile: Tile, seat: Seat, state: inout GameState, events: inout [GameEvent]) -> Tile? {
        var tile = tile
        while tile.isBonus {
            state[seat].flowerCount += 1
            events.append(.flowerRevealed(seat: seat))
            guard let replacement = state.wall.drawFromTail() else { return nil }
            tile = replacement
        }
        return tile
    }

    // MARK: - Discard phase

    private static func applyInDiscardPhase(_ action: Action, seat: Seat, state: GameState, rules: RuleSet) -> StepResult {
        var state = state
        var events: [GameEvent] = []

        switch action {
        case .discard(let tile):
            guard let index = state[seat].concealed.firstIndex(of: tile) else {
                return .rejected(reason: "Tile \(tile.notation) not in hand")
            }
            state[seat].concealed.remove(at: index)
            state.phase = .awaitingClaims(discard: tile, by: seat, responses: [:])
            state.turn = seat
            events.append(.discarded(seat: seat, tile: tile))
            events.append(.claimWindowOpened(discard: tile, by: seat))
            return .applied(state, events: events)

        case .declareWin:
            let player = state[seat]
            guard let decomposition = WinDetector.decompose(concealed: player.concealed, melds: player.melds, rules: rules) else {
                return .rejected(reason: "Hand is not a winning hand")
            }
            let winType: WinType = state.lastTileFromWall ? .bunot : .todas
            let context = AmbitionContext(winType: winType, flowerCount: player.flowerCount)
            let score = Scoring.score(decomposition: decomposition, context: context, rules: rules)
            state.phase = .finished(.won(by: seat, score: score, decomposition: decomposition))
            events.append(.won(by: seat, score: score))
            return .applied(state, events: events)

        case .declareKang(let tile):
            return applyDeclareKang(tile, seat: seat, state: state, rules: rules)

        default:
            return .rejected(reason: "Action \(action) is not legal in .readyToDiscard")
        }
    }

    private static func kangCandidates(for player: Player) -> [Tile] {
        var candidates: [Tile] = []
        var seen = Set<Tile>()
        for tile in player.concealed.sorted() where seen.insert(tile).inserted {
            let concealedCopies = player.concealed.count { $0 == tile }
            let ownsExposedPung = player.melds.contains { $0.kind == .pung && $0.tiles.first == tile }
            if concealedCopies == 4 || (concealedCopies >= 1 && ownsExposedPung) {
                candidates.append(tile)
            }
        }
        return candidates
    }

    private static func applyDeclareKang(_ tile: Tile, seat: Seat, state: GameState, rules: RuleSet) -> StepResult {
        var state = state
        var events: [GameEvent] = []
        let concealedCopies = state[seat].concealed.count { $0 == tile }
        let pungIndex = state[seat].melds.firstIndex { $0.kind == .pung && $0.tiles.first == tile }

        let meld: Meld
        if concealedCopies == 4 {
            // Concealed kang: declared face-up but never claimed, so it does
            // not break the all-up ambition (isExposed stays false).
            state[seat].concealed.removeAll { $0 == tile }
            meld = Meld(kind: .kang, tiles: Array(repeating: tile, count: 4), isExposed: false)
            state[seat].melds.append(meld)
        } else if pungIndex != nil, concealedCopies >= 1 {
            if rules.robAddedKangEnabled {
                state.turn = seat
                state.phase = .awaitingKangRob(tile: tile, by: seat, responses: [:])
                events.append(.kangRobWindowOpened(tile: tile, by: seat))
                return .applied(state, events: events)
            }
            return finishPromotedKang(tile, seat: seat, state: state, events: events)
        } else {
            return .rejected(reason: "No kang available for \(tile.notation)")
        }
        events.append(.kangDeclared(seat: seat, meld: meld))

        // Kang replacement comes from the tail, like a flower replacement.
        guard let replacementRaw = state.wall.drawFromTail(),
              let replacement = settleFlowers(replacementRaw, seat: seat, state: &state, events: &events) else {
            state.phase = .finished(.drawn)
            events.append(.wallExhausted)
            return .applied(state, events: events)
        }
        state[seat].concealed.append(replacement)
        // The replacement is a wall tile, so a win on it is búnot.
        state.lastTileFromWall = true
        state.phase = .readyToDiscard(seat: seat)
        events.append(.drew(seat: seat, tile: replacement))
        return .applied(state, events: events)
    }

    private static func finishPromotedKang(
        _ tile: Tile,
        seat: Seat,
        state initialState: GameState,
        events initialEvents: [GameEvent]
    ) -> StepResult {
        var state = initialState
        var events = initialEvents
        guard let pungIndex = state[seat].melds.firstIndex(where: {
            $0.kind == .pung && $0.tiles.first == tile
        }), let tileIndex = state[seat].concealed.firstIndex(of: tile) else {
            return .rejected(reason: "No exposed pung to promote for \(tile.notation)")
        }
        let wasExposed = state[seat].melds[pungIndex].isExposed
        state[seat].melds.remove(at: pungIndex)
        state[seat].concealed.remove(at: tileIndex)
        let meld = Meld(kind: .kang, tiles: Array(repeating: tile, count: 4), isExposed: wasExposed)
        state[seat].melds.append(meld)
        events.append(.kangDeclared(seat: seat, meld: meld))

        guard let replacementRaw = state.wall.drawFromTail(),
              let replacement = settleFlowers(replacementRaw, seat: seat, state: &state, events: &events) else {
            state.phase = .finished(.drawn)
            events.append(.wallExhausted)
            return .applied(state, events: events)
        }
        state[seat].concealed.append(replacement)
        state.turn = seat
        state.lastTileFromWall = true
        state.phase = .readyToDiscard(seat: seat)
        events.append(.drew(seat: seat, tile: replacement))
        return .applied(state, events: events)
    }

    // MARK: - Rob added kang phase

    private static func applyInKangRobPhase(
        _ action: Action,
        tile: Tile,
        by: Seat,
        responses: [Seat: ClaimResponse],
        state initialState: GameState,
        rules: RuleSet
    ) -> StepResult {
        guard case .respond(let seat, let response) = action else {
            return .rejected(reason: "Only .respond is legal in .awaitingKangRob")
        }
        guard seat != by, responses[seat] == nil else {
            return .rejected(reason: "Seat cannot respond to this kang window")
        }
        if case .claim(let claim) = response {
            guard claim == .win,
                  legalActions(in: initialState, for: seat, rules: rules).contains(action) else {
                return .rejected(reason: "Only a legal win may rob an added kang")
            }
        }

        var state = initialState
        var responses = responses
        responses[seat] = response
        var events: [GameEvent] = [.responded(seat: seat)]
        guard responses.count == 3 else {
            state.phase = .awaitingKangRob(tile: tile, by: by, responses: responses)
            return .applied(state, events: events)
        }

        var winners = responses.compactMap { seat, response -> Seat? in
            response == .claim(.win) ? seat : nil
        }
        winners.sort { $0.distance(after: by) < $1.distance(after: by) }
        guard let winner = winners.first else {
            return finishPromotedKang(tile, seat: by, state: state, events: events)
        }
        guard let proposedIndex = state[by].concealed.firstIndex(of: tile) else {
            return .rejected(reason: "Added kang tile disappeared before resolution")
        }
        state[by].concealed.remove(at: proposedIndex)
        state[winner].concealed.append(tile)
        let player = state[winner]
        guard let decomposition = WinDetector.decompose(
            concealed: player.concealed,
            melds: player.melds,
            rules: rules
        ) else {
            return .rejected(reason: "Robbed-kang win no longer valid")
        }
        let context = AmbitionContext(winType: .robbedKang, flowerCount: player.flowerCount)
        let score = Scoring.score(decomposition: decomposition, context: context, rules: rules)
        state.turn = winner
        state.lastTileFromWall = false
        state.phase = .finished(.won(by: winner, score: score, decomposition: decomposition))
        events.append(.kangRobbed(tile: tile, by: by, winner: winner))
        events.append(.won(by: winner, score: score))
        return .applied(state, events: events)
    }

    // MARK: - Claim phase

    private static func applyInClaimPhase(_ action: Action, discard: Tile, by: Seat, responses: [Seat: ClaimResponse], state: GameState, rules: RuleSet) -> StepResult {
        guard case .respond(let seat, let response) = action else {
            return .rejected(reason: "Only .respond is legal in .awaitingClaims")
        }
        guard seat != by else {
            return .rejected(reason: "Discarder cannot respond to own discard")
        }
        guard responses[seat] == nil else {
            return .rejected(reason: "Seat \(seat) already responded")
        }
        if case .claim(let claim) = response {
            guard legalClaims(for: seat, discard: discard, by: by, state: state, rules: rules).contains(claim) else {
                return .rejected(reason: "Illegal claim \(claim) by seat \(seat)")
            }
        }

        var state = state
        var responses = responses
        responses[seat] = response
        let events: [GameEvent] = [.responded(seat: seat)]

        guard responses.count == 3 else {
            state.phase = .awaitingClaims(discard: discard, by: by, responses: responses)
            return .applied(state, events: events)
        }
        return resolveClaims(discard: discard, by: by, responses: responses, state: state, rules: rules, events: events)
    }

    /// Resolution priority: win > pung/kang > chow. Multiple win claims go to
    /// the claimant nearest in turn order after the discarder.
    private static func resolveClaims(discard: Tile, by: Seat, responses: [Seat: ClaimResponse], state: GameState, rules: RuleSet, events initialEvents: [GameEvent]) -> StepResult {
        var state = state
        var events = initialEvents

        var claims: [(seat: Seat, claim: Claim)] = []
        for (seat, response) in responses {
            if case .claim(let claim) = response {
                claims.append((seat, claim))
            }
        }
        // Dictionary iteration order is unstable; sort by turn-order distance
        // so resolution (and the tie-break among win claims) is deterministic.
        claims.sort { $0.seat.distance(after: by) < $1.seat.distance(after: by) }

        if let winner = claims.first(where: { $0.claim == .win }) {
            let seat = winner.seat
            state[seat].concealed.append(discard)
            let player = state[seat]
            guard let decomposition = WinDetector.decompose(concealed: player.concealed, melds: player.melds, rules: rules) else {
                // Unreachable: legality was checked at respond time.
                return .rejected(reason: "Win claim no longer valid")
            }
            let context = AmbitionContext(winType: .todas, flowerCount: player.flowerCount)
            let score = Scoring.score(decomposition: decomposition, context: context, rules: rules)
            state.turn = seat
            state.phase = .finished(.won(by: seat, score: score, decomposition: decomposition))
            events.append(.won(by: seat, score: score))
            return .applied(state, events: events)
        }

        // At most one pung/kang claim is possible (only three other copies
        // exist), and only the discarder's successor can chow.
        if let meldClaim = claims.first(where: { $0.claim == .kang }) ?? claims.first(where: { $0.claim == .pung }) {
            let seat = meldClaim.seat
            let copies = meldClaim.claim == .kang ? 3 : 2
            for _ in 0..<copies {
                state[seat].concealed.remove(at: state[seat].concealed.firstIndex(of: discard)!)
            }
            let meld = Meld(kind: meldClaim.claim == .kang ? .kang : .pung,
                            tiles: Array(repeating: discard, count: copies + 1),
                            isExposed: true)
            state[seat].melds.append(meld)
            events.append(.meldExposed(seat: seat, meld: meld))

            if meldClaim.claim == .kang {
                guard let replacementRaw = state.wall.drawFromTail(),
                      let replacement = settleFlowers(replacementRaw, seat: seat, state: &state, events: &events) else {
                    state.phase = .finished(.drawn)
                    events.append(.wallExhausted)
                    return .applied(state, events: events)
                }
                state[seat].concealed.append(replacement)
                state.lastTileFromWall = true
                events.append(.drew(seat: seat, tile: replacement))
            } else {
                state.lastTileFromWall = false
            }
            state.turn = seat
            state.phase = .readyToDiscard(seat: seat)
            events.append(.turnAdvanced(to: seat))
            return .applied(state, events: events)
        }

        if let chowClaim = claims.first(where: { if case .chow = $0.claim { true } else { false } }),
           case .chow(let a, let b) = chowClaim.claim {
            let seat = chowClaim.seat
            state[seat].concealed.remove(at: state[seat].concealed.firstIndex(of: a)!)
            state[seat].concealed.remove(at: state[seat].concealed.firstIndex(of: b)!)
            let meld = Meld(kind: .chow, tiles: [a, b, discard], isExposed: true)
            state[seat].melds.append(meld)
            state.lastTileFromWall = false
            state.turn = seat
            state.phase = .readyToDiscard(seat: seat)
            events.append(.meldExposed(seat: seat, meld: meld))
            events.append(.turnAdvanced(to: seat))
            return .applied(state, events: events)
        }

        // Nobody claimed: the discard settles into the river and play passes.
        state[by].discards.append(discard)
        let nextSeat = by.next
        state.turn = nextSeat
        state.phase = .readyToDraw(seat: nextSeat)
        events.append(.discardSettled(tile: discard, by: by))
        events.append(.turnAdvanced(to: nextSeat))
        return .applied(state, events: events)
    }
}
