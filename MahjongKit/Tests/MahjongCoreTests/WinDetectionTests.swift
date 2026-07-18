import Testing
@testable import MahjongCore

// Compact notation: "<rank><suit>", suit ∈ {D, B, C}. See Tile.tiles(_:).

@Suite("Win detection — 5 sets + 1 pair, 17 + kangCount tiles")
struct WinDetectionTests {

    // MARK: - Valid wins

    @Test("All-chow hand wins; detects all-chow and escalera in dots")
    func allChowEscalera() throws {
        let hand = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C")
        let decomp = try #require(WinDetector.decompose(concealed: hand, melds: []))
        #expect(decomp.sets.count == 5)
        #expect(decomp.pair == Tile.tiles("7C 7C"))
        #expect(decomp.sets.allSatisfy { $0.kind == .chow })

        let ambitions = Ambitions.detect(
            decomposition: decomp,
            context: AmbitionContext(winType: .todas, flowerCount: 1)
        )
        #expect(ambitions.contains(.allChow))
        #expect(ambitions.contains(.escalera))
        #expect(!ambitions.contains(.allPung))
        #expect(!ambitions.contains(.noFlower))
    }

    @Test("All-pung hand wins; detects all-pung")
    func allPung() throws {
        let hand = Tile.tiles("1C 1C 1C 2C 2C 2C 3B 3B 3B 4D 4D 4D 5D 5D 5D 9B 9B")
        let decomp = try #require(WinDetector.decompose(concealed: hand, melds: []))
        #expect(decomp.sets.allSatisfy { $0.kind == .pung })

        let ambitions = Ambitions.detect(
            decomposition: decomp,
            context: AmbitionContext(winType: .todas, flowerCount: 2)
        )
        #expect(ambitions.contains(.allPung))
        #expect(!ambitions.contains(.allChow))
        #expect(!ambitions.contains(.escalera))
    }

    @Test("Mixed pungs and chows wins")
    func mixedHand() throws {
        let hand = Tile.tiles("1D 1D 1D 2D 3D 4D 5B 6B 7B 9C 9C 9C 7D 8D 9D 3C 3C")
        let decomp = try #require(WinDetector.decompose(concealed: hand, melds: []))
        #expect(decomp.sets.count == 5)
        #expect(decomp.pair == Tile.tiles("3C 3C"))
    }

    @Test("One kang: 18 tiles = 17 + kangCount")
    func oneKang() throws {
        let kang = Meld(kind: .kang, tiles: Tile.tiles("4B 4B 4B 4B"), isExposed: true)
        let concealed = Tile.tiles("1D 2D 3D 5D 6D 7D 9C 9C 9C 1B 1B 1B 2C 2C")
        let totalTiles = concealed.count + kang.tiles.count
        #expect(totalTiles == 17 + 1)

        let decomp = try #require(WinDetector.decompose(concealed: concealed, melds: [kang]))
        #expect(decomp.sets.count == 5)
        #expect(decomp.sets.contains { $0.kind == .kang })
    }

    @Test("Concealed self-draw: all-up and búnot detected")
    func allUpBunot() throws {
        let hand = Tile.tiles("1C 1C 1C 2C 2C 2C 3B 3B 3B 4D 4D 4D 5D 5D 5D 9B 9B")
        let decomp = try #require(WinDetector.decompose(concealed: hand, melds: []))

        let ambitions = Ambitions.detect(
            decomposition: decomp,
            context: AmbitionContext(winType: .bunot, flowerCount: 0)
        )
        #expect(ambitions.contains(.bunot))
        #expect(!ambitions.contains(.todas))
        #expect(ambitions.contains(.allUp))
        #expect(ambitions.contains(.noFlower))
    }

    // MARK: - Invalid hands

    @Test("Five sets but no pair is rejected")
    func noPair() {
        let hand = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 1C 9C")
        #expect(WinDetector.decompose(concealed: hand, melds: []) == nil)
    }

    @Test("Four sets + pair + illegal floating triple is rejected")
    func floatingTriple() {
        let hand = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 1B 1B 5C 5C 2C 4C 9C")
        #expect(WinDetector.decompose(concealed: hand, melds: []) == nil)
    }

    @Test("Chows cannot cross suits")
    func chowCrossingSuits() {
        // 1D 2D 3B would be the only way to finish — must reject.
        let hand = Tile.tiles("1D 2D 3B 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 7C")
        #expect(WinDetector.decompose(concealed: hand, melds: []) == nil)
    }

    @Test("A waiting (tenpai) hand is not a win")
    func tenpaiHand() {
        // The all-chow winner with one 7C swapped for 8C: no pair remains.
        let hand = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C 8C")
        #expect(WinDetector.decompose(concealed: hand, melds: []) == nil)
    }

    // MARK: - Edge cases

    @Test("Ambiguous hand decomposes deterministically, preferring pungs")
    func deterministicTieBreak() throws {
        // 111 222 333 in dots decomposes as three pungs or three chows.
        let hand = Tile.tiles("1D 1D 1D 2D 2D 2D 3D 3D 3D 7B 8B 9B 5C 6C 7C 9C 9C")
        let decomp = try #require(WinDetector.decompose(concealed: hand, melds: []))
        let dotSets = decomp.sets.filter { $0.tiles.first?.suit == .dots }
        #expect(dotSets.count == 3)
        #expect(dotSets.allSatisfy { $0.kind == .pung })

        // Same input twice ⇒ identical decomposition.
        let again = try #require(WinDetector.decompose(concealed: hand, melds: []))
        #expect(decomp == again)
    }

    @Test("Wrong tile counts are rejected")
    func wrongTileCounts() {
        // 16 tiles (a playing hand, not a winning one).
        let sixteen = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C")
        #expect(WinDetector.decompose(concealed: sixteen, melds: []) == nil)

        // 17 total with a kang present — must be 18.
        let kang = Meld(kind: .kang, tiles: Tile.tiles("4B 4B 4B 4B"), isExposed: true)
        let thirteen = Tile.tiles("1D 2D 3D 5D 6D 7D 9C 9C 9C 1B 1B 1B 2C")
        #expect(thirteen.count + kang.tiles.count == 17)
        #expect(WinDetector.decompose(concealed: thirteen, melds: [kang]) == nil)
    }

    @Test("Bonus tiles never participate in a winning hand")
    func bonusTilesRejected() {
        var hand = Tile.tiles("1D 2D 3D 4D 5D 6D 7D 8D 9D 1B 2B 3B 4B 5B 6B 7C")
        hand.append(.bonus(0))
        #expect(WinDetector.decompose(concealed: hand, melds: []) == nil)
    }
}
