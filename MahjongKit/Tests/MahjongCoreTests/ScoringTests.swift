import Testing
@testable import MahjongCore

// Pins the shipped marker table (FR-RULE-10) and the kang interpretations
// (FR-RULE-12) with exact totals — the simulation gate only checks `>= 1`.

@Suite("Scoring — exact marker totals and kang/ambition interactions")
struct ScoringTests {

    private let rules = RuleSet.standard

    private func score(
        concealed: String,
        melds: [Meld] = [],
        winType: WinType,
        flowers: Int
    ) throws -> Score {
        let decomposition = try #require(
            WinDetector.decompose(concealed: Tile.tiles(concealed), melds: melds),
            "hand should be a valid win"
        )
        return Scoring.score(
            decomposition: decomposition,
            context: AmbitionContext(winType: winType, flowerCount: flowers),
            rules: rules
        )
    }

    // All-chow, escalera in dots (1-2-3, 4-5-6, 7-8-9), pair 7C.
    private let escaleraHand = "1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C"

    @Test("Búnot + all-chow + all-up + escalera + no-flower stacks to exactly 6")
    func bunotStacks() throws {
        let score = try score(concealed: escaleraHand, winType: .bunot, flowers: 0)
        #expect(score.ambitions == [.bunot, .allChow, .allUp, .escalera, .noFlower])
        // 2 (búnot) + 1 + 1 (all-up: fully concealed) + 1 + 1
        #expect(score.markers == 6)
    }

    @Test("Tódas with a flower on the same hand is worth 4")
    func todasSameHand() throws {
        let score = try score(concealed: escaleraHand, winType: .todas, flowers: 1)
        #expect(score.ambitions == [.todas, .allChow, .allUp, .escalera])
        #expect(score.markers == 4)
    }

    @Test("Robbed kang carries its own ambition and the base value")
    func robbedKangBase() throws {
        let mixed = "1D 2D 3D 4D 5D 6D 7B 8B 9B 1B 2B 3B 4C 5C 6C 7C 7C"
        let score = try score(concealed: mixed, winType: .robbedKang, flowers: 2)
        #expect(score.winType == .robbedKang)
        #expect(score.ambitions == [.robbedKang, .allChow, .allUp])
        #expect(score.markers == 3)
    }

    @Test("Escalera needs 1-2-3, 4-5-6 and 7-8-9 in ONE suit")
    func escaleraNeedsOneSuit() throws {
        // Chow lows 1D, 4D, 7B, 1B, 4C — every third missing in each suit.
        let mixed = "1D 2D 3D 4D 5D 6D 7B 8B 9B 1B 2B 3B 4C 5C 6C 7C 7C"
        let score = try score(concealed: mixed, winType: .todas, flowers: 1)
        #expect(score.ambitions.contains(.allChow))
        #expect(!score.ambitions.contains(.escalera))
    }

    @Test("An exposed kang counts as a pung for all-pung and breaks all-up")
    func exposedKangIsPung() throws {
        let kang = Meld(kind: .kang, tiles: Tile.tiles("4B 4B 4B 4B"), isExposed: true)
        let score = try score(
            concealed: "1C 1C 1C 2C 2C 2C 3B 3B 3B 4D 4D 4D 9B 9B",
            melds: [kang],
            winType: .todas,
            flowers: 1
        )
        #expect(score.ambitions == [.todas, .allPung])
        #expect(score.markers == 2)
    }

    @Test("A concealed kang keeps all-up and still counts for all-pung")
    func concealedKangKeepsAllUp() throws {
        let kang = Meld(kind: .kang, tiles: Tile.tiles("4B 4B 4B 4B"), isExposed: false)
        let score = try score(
            concealed: "1C 1C 1C 2C 2C 2C 3B 3B 3B 4D 4D 4D 9B 9B",
            melds: [kang],
            winType: .todas,
            flowers: 1
        )
        #expect(score.ambitions == [.todas, .allPung, .allUp])
        #expect(score.markers == 3)
    }

    @Test("One exposed chow breaks all-up but not all-chow or escalera")
    func exposedChowBreaksAllUp() throws {
        let chow = Meld(kind: .chow, tiles: Tile.tiles("1D 2D 3D"), isExposed: true)
        let score = try score(
            concealed: "4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C",
            melds: [chow],
            winType: .todas,
            flowers: 1
        )
        #expect(score.ambitions == [.todas, .allChow, .escalera])
        #expect(score.markers == 3)
    }

    @Test("The standard table is exactly the PRD's shipped values")
    func standardTable() {
        #expect(rules.ambitionMarkers == [
            .todas: 1, .bunot: 2, .robbedKang: 1,
            .allChow: 1, .allPung: 1, .allUp: 1, .escalera: 1, .noFlower: 1,
        ])
        #expect(rules.jokerEnabled == false)
        #expect(rules.robAddedKangEnabled == true)
    }
}
