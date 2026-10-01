import Foundation

/// Marker scoring only — currency conversion is a stored `RuleSet` rate,
/// deliberately unused in v1.
public enum Scoring {
    public static func score(decomposition: WinDecomposition, context: AmbitionContext, rules: RuleSet) -> Score {
        let ambitions = Ambitions.detect(decomposition: decomposition, context: context)
        let markers = ambitions.reduce(0) { $0 + (rules.ambitionMarkers[$1] ?? 0) }
        return Score(winType: context.winType, ambitions: ambitions, markers: markers)
    }

    /// Scores every valid reading of a winning hand and keeps the one worth
    /// the most markers. Ties keep the earliest reading in the detector's
    /// deterministic order, so a hand with one best reading always resolves
    /// the same way (replays and multiplayer peers agree). nil = not a win.
    public static func best(
        concealed: [Tile],
        melds: [Meld],
        context: AmbitionContext,
        rules: RuleSet
    ) -> (decomposition: WinDecomposition, score: Score)? {
        var best: (decomposition: WinDecomposition, score: Score)?
        for decomposition in WinDetector.allDecompositions(concealed: concealed, melds: melds, rules: rules) {
            let candidate = score(decomposition: decomposition, context: context, rules: rules)
            if best == nil || candidate.markers > best!.score.markers {
                best = (decomposition, candidate)
            }
        }
        return best
    }
}
