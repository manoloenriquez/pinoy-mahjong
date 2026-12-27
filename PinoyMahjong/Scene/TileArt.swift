import SpriteKit
import UIKit
import MahjongCore

/// Renders clean vector tile faces and caches them as textures, keyed by tile
/// identity. If the asset catalog contains an image named "tile_<notation>"
/// (e.g. "tile_5B") it wins, so real art can replace the generated faces
/// without touching any logic.
@MainActor
enum TileArt {
    /// Base design size; nodes scale it down as needed.
    static let designSize = CGSize(width: 60, height: 80)

    /// Kept clear at the top of every face for the corner index, which would
    /// otherwise print over the art.
    private static let indexStrip: CGFloat = 17

    private static var cache: [String: SKTexture] = [:]
    private static var imageCache: [String: UIImage] = [:]

    /// The same face as a UIImage, for SwiftUI surfaces (result sheet, How
    /// to Play). Shares the asset-catalog override and the drawing code.
    static func image(for tile: Tile) -> UIImage {
        let name = tile.isBonus ? "tile_flower" : "tile_\(tile.notation)"
        if let cached = imageCache[name] { return cached }
        let image: UIImage
        if let asset = UIImage(named: name) {
            image = asset
        } else {
            image = UIGraphicsImageRenderer(size: designSize).image { context in
                if tile.isBonus {
                    drawBlank(in: context.cgContext)
                    drawGlyph("花", color: .systemRed, rect: CGRect(x: 8, y: 16, width: 44, height: 48), in: context.cgContext)
                } else {
                    drawFace(tile, in: context.cgContext)
                }
            }
        }
        imageCache[name] = image
        return image
    }

    static func face(for tile: Tile) -> SKTexture {
        texture(named: "tile_\(tile.notation)") { context in
            drawFace(tile, in: context)
        }
    }

    static var back: SKTexture {
        texture(named: "tile_back") { context in
            drawBack(in: context)
        }
    }

    static var flower: SKTexture {
        texture(named: "tile_flower") { context in
            drawBlank(in: context)
            drawGlyph("花", color: .systemRed, rect: CGRect(x: 8, y: 16, width: 44, height: 48), in: context)
        }
    }

    /// Generates and caches every texture up front. Called during menu idle so
    /// the first board render doesn't pay ~30 image-renderer draws on the main
    /// thread right when the player expects the deal to start.
    static func prewarm() {
        for suit in Suit.allCases {
            for rank in 1...9 {
                _ = face(for: .suited(suit, rank))
            }
        }
        _ = face(for: .bonus(0))
        _ = back
        _ = flower
    }

    private static func texture(named name: String, draw: (CGContext) -> Void) -> SKTexture {
        if let cached = cache[name] {
            return cached
        }
        let texture: SKTexture
        if let asset = UIImage(named: name) {
            texture = SKTexture(image: asset)
        } else {
            let renderer = UIGraphicsImageRenderer(size: designSize)
            let image = renderer.image { rendererContext in
                draw(rendererContext.cgContext)
            }
            texture = SKTexture(image: image)
        }
        texture.filteringMode = .linear
        cache[name] = texture
        return texture
    }

    // MARK: - Drawing

    private static func drawBlank(in context: CGContext) {
        let rect = CGRect(origin: .zero, size: designSize)
        let path = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 8)
        UIColor(red: 0.97, green: 0.95, blue: 0.89, alpha: 1).setFill()
        path.fill()
        UIColor(white: 0.55, alpha: 0.9).setStroke()
        path.lineWidth = 1.5
        path.stroke()
        // Subtle top highlight for a bevel feel.
        let highlight = UIBezierPath(roundedRect: CGRect(x: 3, y: 2, width: designSize.width - 6, height: 10), cornerRadius: 5)
        UIColor(white: 1, alpha: 0.55).setFill()
        highlight.fill()
    }

    private static func drawBack(in context: CGContext) {
        let rect = CGRect(origin: .zero, size: designSize)
        let path = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 8)
        UIColor(red: 0.16, green: 0.50, blue: 0.47, alpha: 1).setFill()
        path.fill()
        // Ivory rim: green-on-green backs vanished into the felt.
        UIColor(red: 0.93, green: 0.90, blue: 0.82, alpha: 1).setStroke()
        path.lineWidth = 4
        path.stroke()
        let inner = UIBezierPath(roundedRect: rect.insetBy(dx: 7, dy: 8), cornerRadius: 5)
        UIColor(red: 0.30, green: 0.66, blue: 0.62, alpha: 1).setStroke()
        inner.lineWidth = 2
        inner.stroke()
    }

    private static func drawFace(_ tile: Tile, in context: CGContext) {
        drawBlank(in: context)
        guard case .suited(let suit, let rank) = tile else {
            drawGlyph("花", color: .systemRed, rect: CGRect(x: 8, y: 16, width: 44, height: 48), in: context)
            return
        }
        switch suit {
        case .dots: drawDots(rank: rank)
        case .bamboo: drawBamboo(rank: rank)
        case .characters: drawCharacters(rank: rank, in: context)
        }
    }

    /// Circle layouts per rank, mirroring real dot tiles.
    private static func drawDots(rank: Int) {
        let area = CGRect(x: 8, y: indexStrip, width: 44, height: 58)
        let layouts: [Int: [(CGFloat, CGFloat)]] = [
            1: [(0.5, 0.5)],
            2: [(0.5, 0.25), (0.5, 0.75)],
            3: [(0.25, 0.2), (0.5, 0.5), (0.75, 0.8)],
            4: [(0.28, 0.25), (0.72, 0.25), (0.28, 0.75), (0.72, 0.75)],
            5: [(0.25, 0.22), (0.75, 0.22), (0.5, 0.5), (0.25, 0.78), (0.75, 0.78)],
            6: [(0.3, 0.2), (0.7, 0.2), (0.3, 0.5), (0.7, 0.5), (0.3, 0.8), (0.7, 0.8)],
            7: [(0.22, 0.15), (0.5, 0.24), (0.78, 0.33), (0.3, 0.6), (0.7, 0.6), (0.3, 0.85), (0.7, 0.85)],
            8: [(0.3, 0.15), (0.7, 0.15), (0.3, 0.38), (0.7, 0.38), (0.3, 0.62), (0.7, 0.62), (0.3, 0.85), (0.7, 0.85)],
            9: [(0.25, 0.18), (0.5, 0.18), (0.75, 0.18), (0.25, 0.5), (0.5, 0.5), (0.75, 0.5), (0.25, 0.82), (0.5, 0.82), (0.75, 0.82)],
        ]
        let radius: CGFloat = rank <= 2 ? 9 : (rank <= 5 ? 7 : 5.5)
        let colors: [UIColor] = [
            UIColor(red: 0.15, green: 0.35, blue: 0.7, alpha: 1),
            UIColor(red: 0.7, green: 0.2, blue: 0.2, alpha: 1),
            UIColor(red: 0.15, green: 0.5, blue: 0.3, alpha: 1),
        ]
        for (index, (fx, fy)) in (layouts[rank] ?? []).enumerated() {
            let center = CGPoint(x: area.minX + fx * area.width, y: area.minY + fy * area.height)
            let circle = UIBezierPath(
                arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true
            )
            colors[index % colors.count].setFill()
            circle.fill()
            let pin = UIBezierPath(
                arcCenter: center, radius: radius * 0.4, startAngle: 0, endAngle: .pi * 2, clockwise: true
            )
            UIColor(white: 1, alpha: 0.85).setFill()
            pin.fill()
        }
    }

    /// Vertical stick layouts per rank.
    private static func drawBamboo(rank: Int) {
        let area = CGRect(x: 10, y: indexStrip + 1, width: 40, height: 58)
        let green = UIColor(red: 0.16, green: 0.48, blue: 0.25, alpha: 1)
        let red = UIColor(red: 0.7, green: 0.2, blue: 0.2, alpha: 1)

        func stick(at center: CGPoint, height: CGFloat, color: UIColor) {
            let rect = CGRect(x: center.x - 3, y: center.y - height / 2, width: 6, height: height)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 3)
            color.setFill()
            path.fill()
            // Node band across the middle of the stick.
            let band = CGRect(x: rect.minX, y: center.y - 1, width: rect.width, height: 2)
            UIColor(white: 1, alpha: 0.7).setFill()
            UIBezierPath(rect: band).fill()
        }

        let rows: [Int: [[CGFloat]]] = [
            1: [[0.5]],
            2: [[0.5], [0.5]],
            3: [[0.5], [0.35, 0.65]],
            4: [[0.3, 0.7], [0.3, 0.7]],
            5: [[0.3, 0.7], [0.5], [0.3, 0.7]],
            6: [[0.25, 0.5, 0.75], [0.25, 0.5, 0.75]],
            7: [[0.5], [0.25, 0.5, 0.75], [0.25, 0.5, 0.75]],
            8: [[0.3, 0.7], [0.3, 0.7], [0.3, 0.7], [0.3, 0.7]],
            9: [[0.25, 0.5, 0.75], [0.25, 0.5, 0.75], [0.25, 0.5, 0.75]],
        ]
        guard let layout = rows[rank] else { return }
        let rowHeight = area.height / CGFloat(layout.count)
        let stickHeight = min(rowHeight - 4, 18)
        for (rowIndex, row) in layout.enumerated() {
            let y = area.minY + rowHeight * (CGFloat(rowIndex) + 0.5)
            for (columnIndex, fx) in row.enumerated() {
                let color = (rank == 1 || (rowIndex + columnIndex) % 3 == 2) ? red : green
                stick(at: CGPoint(x: area.minX + fx * area.width, y: y), height: stickHeight, color: color)
            }
        }
    }

    private static func drawCharacters(rank: Int, in context: CGContext) {
        let numerals = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
        drawGlyph(numerals[rank - 1], color: UIColor(red: 0.1, green: 0.25, blue: 0.55, alpha: 1),
                  rect: CGRect(x: 8, y: 18, width: 44, height: 29), in: context)
        drawGlyph("萬", color: UIColor(red: 0.72, green: 0.15, blue: 0.15, alpha: 1),
                  rect: CGRect(x: 8, y: 46, width: 44, height: 30), in: context)
    }

    private static func drawGlyph(_ text: String, color: UIColor, rect: CGRect, in context: CGContext) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let font = UIFont.systemFont(ofSize: rect.height * 0.82, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        string.draw(in: CGRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        ))
    }
}
