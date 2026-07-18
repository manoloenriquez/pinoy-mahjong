import Foundation

/// Marker scoring only — currency conversion is a stored `RuleSet` rate,
/// deliberately unused in v1.
public enum Scoring {
    public static func score(decomposition: WinDecomposition, context: AmbitionContext, rules: RuleSet) -> Score {
        let ambitions = Ambitions.detect(decomposition: decomposition, context: context)
        let markers = ambitions.reduce(0) { $0 + (rules.ambitionMarkers[$1] ?? 0) }
        return Score(winType: context.winType, ambitions: ambitions, markers: markers)
    }
}
