import Foundation
import MahjongCore

public struct GameRunResult: Sendable {
    public var finalState: GameState
    public var actions: [Action]
    public var events: [GameEvent]
    /// Reducer rejections of controller-chosen actions. Empty in a correct
    /// run — controllers only pick from `Reducer.legalActions`.
    public var rejections: [String]
}

/// Headless driver: runs a full hand through `Reducer.apply` with a seat
/// controller deciding every action. No UI, no timing — used by tests and
/// reusable by the app for bot turns.
public enum GameRunner {

    public static func run(
        seed: UInt64,
        controllers: [Seat: any PlayerController],
        rules: RuleSet = .standard,
        maxSteps: Int = 5_000
    ) -> GameRunResult {
        var state = GameState.newGame(seed: seed, rules: rules)
        var actions: [Action] = []
        var events: [GameEvent] = []
        var rejections: [String] = []

        for _ in 0..<maxSteps {
            if case .finished = state.phase { break }
            guard let seat = actingSeat(in: state) else {
                rejections.append("No acting seat for phase \(state.phase)")
                break
            }
            guard let controller = controllers[seat] else {
                rejections.append("No controller for seat \(seat)")
                break
            }
            guard let action = controller.decide(state: state, seat: seat, rules: rules) else {
                rejections.append("Controller for \(seat) returned no action in \(state.phase)")
                break
            }
            switch Reducer.apply(action, to: state, rules: rules) {
            case .applied(let next, let stepEvents):
                state = next
                actions.append(action)
                events.append(contentsOf: stepEvents)
            case .rejected(let reason):
                rejections.append("\(action) rejected: \(reason)")
                return GameRunResult(finalState: state, actions: actions, events: events, rejections: rejections)
            }
        }

        if case .finished = state.phase {} else {
            rejections.append("Game did not finish within \(maxSteps) steps")
        }
        return GameRunResult(finalState: state, actions: actions, events: events, rejections: rejections)
    }

    /// The seat expected to act now. During the claim window responders are
    /// polled in turn order after the discarder, which is deterministic.
    public static func actingSeat(in state: GameState) -> Seat? {
        switch state.phase {
        case .readyToDraw(let seat), .readyToDiscard(let seat):
            return seat
        case .awaitingClaims(_, let by, let responses),
             .awaitingKangRob(_, let by, let responses):
            var seat = by.next
            for _ in 0..<3 {
                if responses[seat] == nil { return seat }
                seat = seat.next
            }
            return nil
        case .finished:
            return nil
        }
    }
}
