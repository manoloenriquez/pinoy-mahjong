import Testing
import UIKit
@testable import PinoyMahjong

/// The board is hand-placed geometry; these keep a tweak for one screen from
/// piling things up on another.
@Suite("Board layout — nothing overlaps at any supported size")
struct BoardLayoutTests {
    struct Device: CustomTestStringConvertible, Sendable {
        let name: String
        let size: CGSize
        var side: CGFloat = 0
        var top: CGFloat = 0
        var bottom: CGFloat = 0
        var testDescription: String { name }
        var layout: BoardLayout {
            BoardLayout(size: size, insets: UIEdgeInsets(top: top, left: side, bottom: bottom, right: side))
        }
    }

    static let devices: [Device] = [
        Device(name: "iPhone SE", size: CGSize(width: 667, height: 375)),
        Device(name: "iPhone mini", size: CGSize(width: 812, height: 375), side: 50, bottom: 21),
        Device(name: "iPhone 17e", size: CGSize(width: 844, height: 390), side: 47, bottom: 21),
        Device(name: "iPhone 18 Pro", size: CGSize(width: 874, height: 402), side: 62, bottom: 21),
        Device(name: "iPhone Air", size: CGSize(width: 912, height: 420), side: 62, bottom: 21),
        Device(name: "iPhone 18 Pro Max", size: CGSize(width: 956, height: 440), side: 62, bottom: 21),
        Device(name: "iPad mini", size: CGSize(width: 1133, height: 744), top: 24, bottom: 20),
        Device(name: "iPad Pro 13", size: CGSize(width: 1376, height: 1032), top: 24, bottom: 20),
    ]

    /// Everything a late hand can put on the table, as named rectangles.
    private func furniture(_ l: BoardLayout, riverTiles: Int) -> [(name: String, rect: CGRect)] {
        let s = l.scale
        var items: [(String, CGRect)] = []
        let screen = CGRect(origin: .zero, size: l.size)
        items.append(("toolbar", CGRect(
            x: 0, y: screen.maxY - l.insets.top - BoardLayout.toolbarHeight,
            width: screen.width, height: l.insets.top + BoardLayout.toolbarHeight
        )))
        items.append(("own hand", CGRect(
            x: 16 * s, y: l.seat(0).handCenter.y - l.humanTile.height / 2,
            width: screen.width - 32 * s, height: l.humanTile.height
        )))
        items.append(("raised tile", CGRect(
            x: screen.width - l.insets.right - l.actionBarTrailingPadding - 60,
            y: l.humanHandTop, width: l.humanTile.width, height: l.selectionLift
        )))
        items.append(("discard button", CGRect(
            x: screen.width - l.insets.right - l.actionBarTrailingPadding - 105,
            y: l.insets.bottom + l.actionBarBottomPadding,
            width: 105, height: 40
        )))
        for offset in 0..<4 {
            let f = l.seat(offset)
            if offset == 2 {
                let width = 16 * (l.backTile.width + 2)
                items.append(("hand 2", CGRect(
                    x: f.handCenter.x - width / 2, y: f.handCenter.y - l.backTile.height / 2,
                    width: width, height: l.backTile.height
                )))
            } else if offset != 0 {
                let span = l.sideHandSpan(offset, ownSets: 5)
                items.append(("hand \(offset)", CGRect(
                    x: f.handCenter.x - l.backTile.height / 2, y: span.lowerBound - l.backTile.width / 2,
                    width: l.backTile.height, height: span.upperBound - span.lowerBound + l.backTile.width
                )))
            }
            let length = l.meldStripLength(offset)
            let end = CGPoint(x: f.meldCenter.x + cos(f.rotation) * length, y: f.meldCenter.y + sin(f.rotation) * length)
            items.append(("sets \(offset)", l.tileRect(at: f.meldCenter, size: l.meldTile, offset: offset)
                .union(l.tileRect(at: end, size: l.meldTile, offset: offset))))
            let river = (0..<riverTiles)
                .map { l.tileRect(at: l.riverSlot(offset, index: $0), size: l.riverTile, offset: offset) }
                .reduce(CGRect.null) { $0.union($1) }
            items.append(("river \(offset)", river))
            // The turn ring, at the top of its pulse, encloses the badge.
            let ring = l.turnRingCenter(offset)
            items.append(("badge \(offset)", CGRect(x: ring.x, y: ring.y, width: 0, height: 0)
                .insetBy(dx: -l.turnRingReach, dy: -l.turnRingReach)))
            items.append(("name \(offset)", CGRect(
                x: f.namePosition.x - l.nameMaxWidth / 2, y: f.namePosition.y - 7 * s,
                width: l.nameMaxWidth, height: 14 * s
            )))
            items.append(("flowers \(offset)", CGRect(x: f.flowerPosition.x - 15 * s, y: f.flowerPosition.y - 2 * s, width: 30 * s, height: 13 * s)))
        }
        return items
    }

    @Test("Twelve discards each: every element has its own space", arguments: devices)
    func noOverlap(device: Device) {
        let items = furniture(device.layout, riverTiles: 12)
        for i in items.indices {
            for j in items.indices where j > i {
                let hit = items[i].rect.intersection(items[j].rect)
                #expect(hit.isNull || hit.width < 0.5 || hit.height < 0.5,
                        "\(items[i].name) overlaps \(items[j].name) by \(hit.size)")
            }
        }
    }

    @Test("Everything stays on screen", arguments: devices)
    func onScreen(device: Device) {
        let screen = CGRect(origin: .zero, size: device.size).insetBy(dx: -0.5, dy: -0.5)
        for item in furniture(device.layout, riverTiles: 18) {
            #expect(screen.contains(item.rect), "\(item.name) leaves the screen: \(item.rect)")
        }
    }
}
