import Testing
@testable import MahjongCore

@Suite("Wall composition, determinism, and flower handling")
struct WallTests {

    @Test("Standard wall holds 144 tiles: 108 suited ×4 + 36 bonus")
    func composition() {
        var rng = SeededRNG(seed: 42)
        let wall = Wall.standard(using: &rng)
        #expect(wall.count == 144)

        var counts: [Tile: Int] = [:]
        for tile in wall.tiles {
            counts[tile, default: 0] += 1
        }
        for suit in Suit.allCases {
            for rank in 1...9 {
                #expect(counts[.suited(suit, rank)] == 4)
            }
        }
        #expect(wall.tiles.count(where: \.isBonus) == 36)
        for index in 0..<36 {
            #expect(counts[.bonus(index)] == 1)
        }
    }

    @Test("Same seed shuffles identically; different seeds differ")
    func shuffleDeterminism() {
        var rngA = SeededRNG(seed: 7)
        var rngB = SeededRNG(seed: 7)
        var rngC = SeededRNG(seed: 8)
        #expect(Wall.standard(using: &rngA) == Wall.standard(using: &rngB))
        #expect(Wall.standard(using: &rngA) != Wall.standard(using: &rngC))
    }

    @Test("Head and tail draws come from opposite ends")
    func drawEnds() {
        var wall = Wall(tiles: Tile.tiles("1D 2D 3D"))
        #expect(wall.drawFromHead() == Tile.tiles("1D")[0])
        #expect(wall.drawFromTail() == Tile.tiles("3D")[0])
        #expect(wall.count == 1)
        #expect(wall.drawFromHead() == Tile.tiles("2D")[0])
        #expect(wall.drawFromHead() == nil)
        #expect(wall.drawFromTail() == nil)
    }

    @Test("Opening deal: 17/16/16/16, flower-free hands, counts reconcile")
    func openingDeal() {
        for seed: UInt64 in [1, 2, 3, 99, 12345] {
            let state = GameState.newGame(seed: seed)
            #expect(state[state.dealer].concealed.count == 17)
            for seat in Seat.allCases where seat != state.dealer {
                #expect(state[seat].concealed.count == 16)
            }
            for seat in Seat.allCases {
                #expect(!state[seat].concealed.contains(where: { $0.isBonus }))
            }
            guard case .readyToDiscard(let seat) = state.phase else {
                Issue.record("Expected dealer to discard first, got \(state.phase)")
                continue
            }
            #expect(seat == state.dealer)

            // 65 dealt + one replacement per revealed flower left the wall.
            let flowers = Seat.allCases.reduce(0) { $0 + state[$1].flowerCount }
            #expect(state.wall.count == 144 - 65 - flowers)
        }
    }

    @Test("Same seed produces an identical opening state")
    func dealDeterminism() {
        #expect(GameState.newGame(seed: 123) == GameState.newGame(seed: 123))
        #expect(GameState.newGame(seed: 123) != GameState.newGame(seed: 124))
    }
}
