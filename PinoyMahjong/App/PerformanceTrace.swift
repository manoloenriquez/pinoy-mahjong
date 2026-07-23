#if DEBUG
import Foundation
import os

/// Points-of-interest intervals for Instruments. These deliberately avoid
/// logging game data; they only identify work that can delay an interaction.
enum PerformanceTrace {
    enum Startup {
        case newGame
        case resume
    }

    private static let log = OSLog(
        subsystem: "com.manoloenriquez.PinoyMahjong",
        category: .pointsOfInterest
    )

    @MainActor private static var startup: (
        kind: Startup,
        id: OSSignpostID
    )?

    static func measure<T>(_ name: StaticString, _ operation: () throws -> T) rethrows -> T {
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        defer { os_signpost(.end, log: log, name: name, signpostID: id) }
        return try operation()
    }

    @MainActor
    static func beginStartup(_ kind: Startup) {
        cancelStartup()
        let id = OSSignpostID(log: log)
        startup = (kind, id)
        switch kind {
        case .newGame:
            os_signpost(.begin, log: log, name: "New Game to First Board", signpostID: id)
        case .resume:
            os_signpost(.begin, log: log, name: "Resume to First Board", signpostID: id)
        }
    }

    @MainActor
    static func firstBoardRendered() {
        guard let startup else { return }
        self.startup = nil
        switch startup.kind {
        case .newGame:
            os_signpost(.end, log: log, name: "New Game to First Board", signpostID: startup.id)
        case .resume:
            os_signpost(.end, log: log, name: "Resume to First Board", signpostID: startup.id)
        }
    }

    @MainActor
    static func cancelStartup() {
        guard let startup else { return }
        self.startup = nil
        switch startup.kind {
        case .newGame:
            os_signpost(.end, log: log, name: "New Game to First Board", signpostID: startup.id)
        case .resume:
            os_signpost(.end, log: log, name: "Resume to First Board", signpostID: startup.id)
        }
    }
}
#else
enum PerformanceTrace {
    enum Startup { case newGame, resume }

    static func measure<T>(_ name: StaticString, _ operation: () throws -> T) rethrows -> T {
        try operation()
    }

    @MainActor static func beginStartup(_ kind: Startup) {}
    @MainActor static func firstBoardRendered() {}
    @MainActor static func cancelStartup() {}
}
#endif
