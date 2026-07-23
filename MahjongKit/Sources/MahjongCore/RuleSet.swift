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
    /// Whether the fourth tile used to promote an exposed pung can be won by
    /// another player before the kang completes.
    public var robAddedKangEnabled: Bool
    /// Currency-per-marker conversion. Stored for a future payout UI; v1
    /// computes markers only and never reads this.
    public var currencyPerMarker: Double

    public init(
        ambitionMarkers: [Ambition: Int],
        jokerEnabled: Bool = false,
        robAddedKangEnabled: Bool = true,
        currencyPerMarker: Double = 1.0
    ) {
        self.ambitionMarkers = ambitionMarkers
        self.jokerEnabled = jokerEnabled
        self.robAddedKangEnabled = robAddedKangEnabled
        self.currencyPerMarker = currencyPerMarker
    }

    private enum CodingKeys: String, CodingKey {
        case ambitionMarkers, jokerEnabled, robAddedKangEnabled, currencyPerMarker
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ambitionMarkers = try values.decode([Ambition: Int].self, forKey: .ambitionMarkers)
        if ambitionMarkers[.robbedKang] == nil {
            ambitionMarkers[.robbedKang] = ambitionMarkers[.todas] ?? 1
        }
        jokerEnabled = try values.decode(Bool.self, forKey: .jokerEnabled)
        robAddedKangEnabled = try values.decodeIfPresent(Bool.self, forKey: .robAddedKangEnabled) ?? true
        currencyPerMarker = try values.decode(Double.self, forKey: .currencyPerMarker)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(ambitionMarkers, forKey: .ambitionMarkers)
        try values.encode(jokerEnabled, forKey: .jokerEnabled)
        try values.encode(robAddedKangEnabled, forKey: .robAddedKangEnabled)
        try values.encode(currencyPerMarker, forKey: .currencyPerMarker)
    }

    public static let standard = RuleSet(
        ambitionMarkers: [
            .todas: 1,
            .bunot: 2,
            .robbedKang: 1,
            // House ambition values vary table to table; +1 each is a simple
            // default. Tune here in data, never in engine code.
            .allChow: 1,
            .allPung: 1,
            .allUp: 1,
            .escalera: 1,
            .noFlower: 1,
        ],
        jokerEnabled: false,
        robAddedKangEnabled: true,
        currencyPerMarker: 1.0
    )
}
