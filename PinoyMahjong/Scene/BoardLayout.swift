import CoreGraphics
import UIKit

/// Where everything on the table goes. Pure geometry (scene coordinates, y
/// up) shared by the SpriteKit board and the SwiftUI controls laid over it,
/// so the two can never disagree about where the hand or the exposed sets are.
///
/// Positions are addressed by `offset`: how many turns after the local player
/// a seat acts (0 bottom, 1 right, 2 across, 3 left). All constants are in
/// board units and multiply by `scale`; the tightest supported board is about
/// 880 × 405 units (a landscape iPhone).
struct BoardLayout {
    /// The FULL view size, including the area under the notch and home bar.
    let size: CGSize
    let insets: UIEdgeInsets

    /// ~1 on current iPhones, below 1 on smaller phones (so the 17-tile hand
    /// always fits, no floor), up to 1.6 on iPad.
    var scale: CGFloat { min(min(size.width / 880, size.height / 400), 1.6) }

    /// Height of the SwiftUI toolbar strip, which sits below the top inset.
    static let toolbarHeight: CGFloat = 52

    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }
    var safeLeft: CGFloat { insets.left + 12 * scale }
    var safeRight: CGFloat { size.width - insets.right - 12 * scale }
    var safeTop: CGFloat { size.height - (insets.top + Self.toolbarHeight) - 14 * scale }
    var safeBottom: CGFloat { insets.bottom + 12 * scale }

    var humanTile: CGSize { CGSize(width: 44 * scale, height: 58 * scale) }
    var backTile: CGSize { CGSize(width: 17 * scale, height: 23 * scale) }
    var riverTile: CGSize { CGSize(width: 21 * scale, height: 28 * scale) }
    var meldTile: CGSize { CGSize(width: 27 * scale, height: 36 * scale) }

    /// The pulsing ring around the wind badge of whoever is acting, and how
    /// far it reaches at its widest. Names stay outside that reach.
    var turnRingRadius: CGFloat { 15 * scale }
    var turnRingReach: CGFloat { turnRingRadius * 1.2 + 1.5 }
    func turnRingCenter(_ offset: Int) -> CGPoint {
        let badge = seat(offset).badgePosition
        return CGPoint(x: badge.x, y: badge.y + 5 * scale)
    }

    /// Longer player names are shortened to fit this.
    var nameMaxWidth: CGFloat { 72 * scale }

    /// How far a selected tile rises out of the hand.
    var selectionLift: CGFloat { 12 * scale }

    /// Top edge of the local player's hand row.
    var humanHandTop: CGFloat { seat(0).handCenter.y + humanTile.height / 2 }

    // MARK: - Controls over the board (distances from the safe-area edges)

    /// Discard / Win / Kang sit on a line clear of a raised tile, below the
    /// right seat's river and left of the local player's exposed sets.
    var actionBarBottomPadding: CGFloat { max(0, humanHandTop + selectionLift + 2 * scale - insets.bottom) }
    var actionBarTrailingPadding: CGFloat {
        let laneLeft = seat(0).meldCenter.x - meldTile.width / 2 - 6 * scale
        return max(0, size.width - insets.right - laneLeft)
    }

    // MARK: - Seats

    struct SeatFrame {
        var handCenter: CGPoint
        /// First tile of the exposed-set strip; the strip grows along `rotation`.
        var meldCenter: CGPoint
        var riverOrigin: CGPoint
        var rotation: CGFloat
        var badgePosition: CGPoint
        var flowerPosition: CGPoint
        var namePosition: CGPoint
    }

    func seat(_ offset: Int) -> SeatFrame {
        let c = center
        let s = scale
        switch offset {
        case 0:
            // Identity sits between the left column and the river: at the very
            // edge it ran under the Dynamic Island and the left seat's tiles.
            return SeatFrame(
                handCenter: CGPoint(x: c.x, y: max(46 * s, safeBottom + humanTile.height / 2)),
                meldCenter: CGPoint(x: safeRight - 126 * s, y: max(112 * s, safeBottom + 70 * s)),
                riverOrigin: CGPoint(x: c.x - 84 * s, y: c.y - 64 * s),
                rotation: 0,
                badgePosition: CGPoint(x: safeLeft + 94 * s, y: humanTopEdge + 16 * s),
                flowerPosition: CGPoint(x: safeLeft + 154 * s, y: humanTopEdge + 5 * s),
                namePosition: CGPoint(x: safeLeft + 154 * s, y: humanTopEdge + 27 * s)
            )
        case 1:
            return SeatFrame(
                handCenter: CGPoint(x: safeRight - 12 * s, y: c.y),
                meldCenter: CGPoint(x: safeRight - 52 * s, y: sideMeldLowest(besideOwnMelds: true)),
                // Raised so its lowest tile clears the Discard button.
                riverOrigin: CGPoint(x: c.x + 108 * s, y: c.y + 19 * s),
                rotation: .pi / 2,
                // Inboard of the exposed-set lane, which used to cover it.
                badgePosition: CGPoint(x: safeRight - 122 * s, y: c.y + 20 * s),
                flowerPosition: CGPoint(x: safeRight - 164 * s, y: c.y + 20 * s),
                namePosition: CGPoint(x: safeRight - 122 * s, y: c.y + 52 * s)
            )
        case 2:
            return SeatFrame(
                handCenter: CGPoint(x: c.x, y: safeTop),
                meldCenter: CGPoint(x: safeLeft + 186 * s, y: safeTop - 38 * s),
                // Centred between the side rivers so neither can touch it.
                riverOrigin: CGPoint(x: c.x + 8 * s, y: c.y + 72 * s),
                rotation: .pi,
                badgePosition: CGPoint(x: c.x + 210 * s, y: safeTop - 16 * s),
                flowerPosition: CGPoint(x: c.x + 256 * s, y: safeTop - 16 * s),
                namePosition: CGPoint(x: c.x + 210 * s, y: safeTop - 39 * s)
            )
        default:
            return SeatFrame(
                handCenter: CGPoint(x: safeLeft + 12 * s, y: c.y),
                meldCenter: CGPoint(x: safeLeft + 52 * s, y: leftMeldHighest),
                riverOrigin: CGPoint(x: c.x - 108 * s, y: c.y + 44 * s),
                rotation: -.pi / 2,
                badgePosition: CGPoint(x: safeLeft + 122 * s, y: c.y - 54 * s),
                flowerPosition: CGPoint(x: safeLeft + 164 * s, y: c.y - 54 * s),
                namePosition: CGPoint(x: safeLeft + 122 * s, y: c.y - 22 * s)
            )
        }
    }

    /// `humanHandTop` without going through `seat(0)` (which needs it).
    private var humanTopEdge: CGFloat {
        max(46 * scale, safeBottom + humanTile.height / 2) + humanTile.height / 2
    }

    // MARK: - Side columns

    /// Lowest and highest tile centers for a side seat's face-down row. The
    /// right one moves up once the local player's exposed sets (two or more
    /// fill the corner) would run underneath it.
    func sideHandSpan(_ offset: Int, ownSets: Int) -> ClosedRange<CGFloat> {
        let floor = offset == 1 && ownSets >= 2
            ? max(112 * scale, safeBottom + 70 * scale) + meldTile.height / 2
            : humanTopEdge
        let low = floor + 8 * scale + backTile.width / 2
        let high = safeTop - backTile.height / 2 - 8 * scale - backTile.width / 2
        return low...max(low, high)
    }

    private func sideMeldLowest(besideOwnMelds: Bool) -> CGFloat {
        let below = besideOwnMelds
            ? max(112 * scale, safeBottom + 70 * scale) + meldTile.height / 2
            : humanTopEdge
        return below + 8 * scale + meldTile.width / 2
    }

    /// Stays below the strip of the seat across, which grows into this corner.
    private var leftMeldHighest: CGFloat {
        safeTop - 38 * scale - meldTile.height / 2 - 8 * scale - meldTile.width / 2
    }

    /// Distance the exposed-set strip may cover from its first tile's center
    /// to its last. Longer strips compress their pitch to fit.
    func meldStripLength(_ offset: Int) -> CGFloat {
        let s = scale
        switch offset {
        case 0:
            return max(0, safeRight - meldTile.width / 2 - seat(0).meldCenter.x)
        case 1:
            let high = safeTop - backTile.height / 2 - 8 * s - meldTile.width / 2
            return max(0, high - seat(1).meldCenter.y)
        case 2:
            // Stop short of the left seat's face-down tiles.
            let leftHandEdge = seat(3).handCenter.x + backTile.height / 2
            return max(0, seat(2).meldCenter.x - (leftHandEdge + 5 * s + meldTile.width / 2))
        default:
            return max(0, seat(3).meldCenter.y - sideMeldLowest(besideOwnMelds: false))
        }
    }

    // MARK: - Rivers

    /// The top and bottom rivers are wider than the side ones because they
    /// have only two rows before reaching a hand.
    static func riverColumns(_ offset: Int) -> Int { offset.isMultiple(of: 2) ? 7 : 6 }

    /// Center of the `index`-th settled discard. Rows grow from the middle of
    /// the table toward the seat's own hand.
    func riverSlot(_ offset: Int, index: Int) -> CGPoint {
        let f = seat(offset)
        let perRow = Self.riverColumns(offset)
        let along = (CGFloat(index % perRow) - CGFloat(perRow - 1) / 2) * (riverTile.width + 2)
        let outward = CGFloat(index / perRow) * (riverTile.height + 2)
        return CGPoint(
            x: f.riverOrigin.x + cos(f.rotation) * along + sin(f.rotation) * outward,
            y: f.riverOrigin.y + sin(f.rotation) * along - cos(f.rotation) * outward
        )
    }

    /// Bounds of a tile whose center is `point`, for a seat's rotation.
    func tileRect(at point: CGPoint, size tile: CGSize, offset: Int) -> CGRect {
        let sideways = !offset.isMultiple(of: 2)
        let w = sideways ? tile.height : tile.width
        let h = sideways ? tile.width : tile.height
        return CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h)
    }
}
