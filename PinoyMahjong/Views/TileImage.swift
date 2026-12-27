import SwiftUI
import MahjongCore

/// A tile face for SwiftUI chrome, with its corner index (rank + suit glyph)
/// so it reads without the art, and a spoken name for VoiceOver.
struct TileImage: View {
    let tile: Tile
    var width: CGFloat = 30

    var body: some View {
        Image(uiImage: TileArt.image(for: tile))
            .resizable()
            .aspectRatio(TileArt.designSize, contentMode: .fit)
            .frame(width: width)
            .overlay(alignment: .topLeading) {
                Text(tile.cornerIndex)
                    .font(.system(size: max(7, width * 0.28), weight: .heavy))
                    .foregroundStyle(.black.opacity(0.75))
                    .padding(.leading, width * 0.06)
                    .padding(.top, width * 0.02)
            }
            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            .accessibilityElement()
            .accessibilityLabel(tile.displayName)
    }
}

/// A set or pair laid out as touching tiles, labelled as one element
/// ("Pung of 3 Characters, claimed").
struct TileGroupView: View {
    let tiles: [Tile]
    let label: String
    var width: CGFloat = 26

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                TileImage(tile: tile, width: width)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
