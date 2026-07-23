import Testing
import MahjongCore
@testable import PinoyMahjong

@Suite("Hand presentation identity")
struct HandPresentationTests {
    @Test("The exact drawn duplicate remains separated and selectable")
    func duplicateDrawIdentity() {
        let tiles = Tile.tiles("1D 5D 2D 5D")
        let slots = HandPresentation.slots(concealed: tiles, drawnIndex: 3, sortMode: .suit)

        #expect(slots.map(\.concealedIndex) == [0, 2, 1, 3])
        #expect(slots.last?.tile == Tile.tiles("5D")[0])
        #expect(slots.last?.concealedIndex == 3)
        #expect(slots.last?.isDrawn == true)
        #expect(slots.filter { $0.tile == Tile.tiles("5D")[0] }.map(\.concealedIndex) == [1, 3])
    }

    @Test("A stale drawn index safely falls back to a fully sorted hand")
    func staleDrawIdentity() {
        let tiles = Tile.tiles("3D 1D 2D")
        let slots = HandPresentation.slots(concealed: tiles, drawnIndex: 99, sortMode: .suit)
        #expect(slots.map(\.tile) == Tile.tiles("1D 2D 3D"))
        #expect(slots.allSatisfy { !$0.isDrawn })
    }
}
