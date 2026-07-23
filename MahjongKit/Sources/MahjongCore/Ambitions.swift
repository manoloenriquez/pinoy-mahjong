import Foundation

public enum Ambition: String, Codable, Sendable, CaseIterable, Hashable {
    case bunot, todas, robbedKang, allChow, allPung, allUp, escalera, noFlower
}

/// Game context an ambition may depend on beyond the decomposition itself.
public struct AmbitionContext: Sendable, Equatable {
    public var winType: WinType
    public var flowerCount: Int

    public init(winType: WinType, flowerCount: Int) {
        self.winType = winType
        self.flowerCount = flowerCount
    }
}

/// Pure detectors over an already-validated winning decomposition. These never
/// participate in the win search itself.
public enum Ambitions {
    public static func detect(decomposition: WinDecomposition, context: AmbitionContext) -> [Ambition] {
        var result: [Ambition] = []
        switch context.winType {
        case .bunot: result.append(.bunot)
        case .todas: result.append(.todas)
        case .robbedKang: result.append(.robbedKang)
        }
        let sets = decomposition.sets
        if sets.allSatisfy({ $0.kind == .chow }) {
            result.append(.allChow)
        }
        // A kang is a four-tile pung for all-pung purposes — simplest
        // interpretation; house rules vary.
        if sets.allSatisfy({ $0.kind == .pung || $0.kind == .kang }) {
            result.append(.allPung)
        }
        if sets.allSatisfy({ !$0.isExposed }) {
            result.append(.allUp)
        }
        if hasEscalera(sets) {
            result.append(.escalera)
        }
        if context.flowerCount == 0 {
            result.append(.noFlower)
        }
        return result
    }

    /// 1-2-3, 4-5-6 and 7-8-9 chows all present in a single suit.
    private static func hasEscalera(_ sets: [Meld]) -> Bool {
        for suit in Suit.allCases {
            let chowLows = Set(sets.compactMap { meld -> Int? in
                guard meld.kind == .chow, meld.tiles.first?.suit == suit else { return nil }
                return meld.tiles.first?.rank
            })
            if chowLows.isSuperset(of: [1, 4, 7]) {
                return true
            }
        }
        return false
    }
}
