import Foundation
import MahjongCore

/// Stable, app-side identity for one concealed tile. MahjongCore deliberately
/// models identical copies as equal values; the renderer still needs to know
/// which physical slot the player tapped (especially for the separated draw).
struct HandTileSlot: Equatable, Hashable, Sendable {
    let concealedIndex: Int
    let tile: Tile
    let isDrawn: Bool
}

enum HandPresentation {
    static func slots(
        concealed: [Tile],
        drawnIndex: Int?,
        sortMode: HandSortMode
    ) -> [HandTileSlot] {
        let validDrawnIndex = drawnIndex.flatMap { concealed.indices.contains($0) ? $0 : nil }
        var indexed = concealed.enumerated().filter { $0.offset != validDrawnIndex }
        let orderedValues = HandSort.order(indexed.map(\.element), mode: sortMode)
        var ordered: [HandTileSlot] = []
        ordered.reserveCapacity(concealed.count)

        // Match each sorted value back to one unused source index. Equal tile
        // values remain separate slots even though MahjongCore treats them as
        // interchangeable for legal actions.
        for tile in orderedValues {
            guard let match = indexed.firstIndex(where: { $0.element == tile }) else { continue }
            let source = indexed.remove(at: match)
            ordered.append(HandTileSlot(concealedIndex: source.offset, tile: source.element, isDrawn: false))
        }
        if let validDrawnIndex {
            ordered.append(HandTileSlot(
                concealedIndex: validDrawnIndex,
                tile: concealed[validDrawnIndex],
                isDrawn: true
            ))
        }
        return ordered
    }
}
