import Foundation

/// All variable rules live here as data. The engine reads this; a different
/// preset must change behavior without touching engine code.
public struct RuleSet: Codable, Sendable, Equatable {
    /// Markers awarded per detected ambition. Exactly one of `.todas`/`.bunot`
    /// applies to every win, so the base win value lives in this table too
    /// (base 1, búnot 2 in the standard preset).
    public var ambitionMarkers: [Ambition: Int]
    /// v1 extension point only — the win detector implements no wild logic
    /// and preconditions this stays false.
    public var jokerEnabled: Bool
    /// Currency-per-marker conversion. Stored for a future payout UI; v1
    /// computes markers only and never reads this.
    public var currencyPerMarker: Double

    public init(ambitionMarkers: [Ambition: Int], jokerEnabled: Bool = false, currencyPerMarker: Double = 1.0) {
        self.ambitionMarkers = ambitionMarkers
        self.jokerEnabled = jokerEnabled
        self.currencyPerMarker = currencyPerMarker
    }

    public static let standard = RuleSet(
        ambitionMarkers: [
            .todas: 1,
            .bunot: 2,
            // House ambition values vary table to table; +1 each is a simple
            // default. Tune here in data, never in engine code.
            .allChow: 1,
            .allPung: 1,
            .allUp: 1,
            .escalera: 1,
            .noFlower: 1,
        ],
        jokerEnabled: false,
        currencyPerMarker: 1.0
    )
}
