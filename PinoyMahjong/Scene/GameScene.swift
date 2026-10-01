import SpriteKit
import UIKit
import MahjongCore

/// Pure renderer for the board. Holds NO authoritative game state — the view
/// model owns `GameState`; the scene only receives committed states to draw
/// and (old → new) transitions to animate. `lastRendered` below is a render
/// cache for relayout on resize, never a source of truth.
final class GameScene: SKScene {

    /// Human tile taps route back to the view model; the scene decides nothing.
    var onTileTapped: ((HandTileSlot) -> Void)?

    /// Global corner-index switch — the future "purist mode" hook. Default on;
    /// no UI for it this round.
    @MainActor static var showsTileIndices = true

    private var lastRendered: GameState?
    private var selectedHandTile: HandTileSlot?

    // View-only display concerns pushed by the view model (never authoritative
    // game state): hand ordering, the newest settled discard's marker, and the
    // human's just-drawn tile (rendered apart from the sorted hand).
    private var sortMode: HandSortMode = .suit
    private var lastSettledDiscard: DiscardRef?
    private var drawnTileIndex: Int?
    private var coachTile: Tile?
    /// Animation pace multiplier (1 = hand-tuned normal). Transient animations
    /// scale via `effectsLayer.speed`, so a mid-game change even retimes
    /// in-flight effects; awaited durations scale in `animate`/`presentDeal`.
    private var speedMultiplier: Double = 1
    /// Physical screen cutouts and home-indicator margins. SpriteView draws
    /// edge-to-edge, so the scene must explicitly keep interactive/readable
    /// content inside these insets.
    private var viewportInsets = UIEdgeInsets.zero
    /// Setting `SKScene.size` invokes `didChangeSize` immediately. A viewport
    /// update also changes safe-area insets, so suppress that intermediate
    /// render and redraw once after both values are installed.
    private var isBatchingViewportUpdate = false

    func updateViewport(size newSize: CGSize, top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        let updated = UIEdgeInsets(top: top, left: left, bottom: bottom, right: right)
        let sizeChanged = newSize != size
        let insetsChanged = !viewportInsets.approximatelyEquals(updated)
        guard sizeChanged || insetsChanged else { return }

        isBatchingViewportUpdate = true
        viewportInsets = updated
        if sizeChanged {
            size = newSize
        }
        isBatchingViewportUpdate = false
        if let lastRendered { render(lastRendered) }
    }

    /// Extra space between the sorted hand and the separated drawn tile.
    private var drawnTileGap: CGFloat { 14 * bs }

    /// The one active transient action label — replaced, never queued, so fast
    /// consecutive bot turns can't stack overlapping labels.
    private var actionLabel: SKNode?

    /// The seat this device's player occupies — rendered at the bottom, with
    /// the other seats rotated around it. Set once at scene wiring; east for
    /// solo games, the assigned seat in multiplayer.
    var localSeat: Seat = .east

    // Layer per concern so sync can rebuild each cheaply.
    private let feltLayer = SKNode()
    private let handLayers: [SKNode] = Seat.allCases.map { _ in SKNode() }
    private let meldLayers: [SKNode] = Seat.allCases.map { _ in SKNode() }
    private let riverLayers: [SKNode] = Seat.allCases.map { _ in SKNode() }
    private let infoLayer = SKNode()
    private let effectsLayer = SKNode()

    // Board zoom is camera-only: layout and touch mapping stay in the fixed
    // design space, and `touch.location(in: self)` already accounts for the
    // camera. Scale < 1 means zoomed in; 1 is the full board.
    private let boardCamera = SKCameraNode()
    private var pinchStartScale: CGFloat = 1
    private var gesturesInstalled = false
    private let minCameraScale: CGFloat = 0.55

    // MARK: - Scene lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.09, green: 0.30, blue: 0.22, alpha: 1)
        // Fixed design space + aspectFit: on iPad the whole board (and its
        // tiles) scales up to fit the wider screen; letterbox bars blend with
        // the felt background color.
        // Full-screen board on every device: the scene tracks the view size
        // and `bs` scales tiles/layout up on larger screens instead of
        // letterboxing the iPhone proportions.
        scaleMode = .resizeFill
        addChild(feltLayer)
        for layer in handLayers + meldLayers + riverLayers {
            addChild(layer)
        }
        addChild(infoLayer)
        addChild(effectsLayer)
        if camera == nil {
            boardCamera.position = CGPoint(x: size.width / 2, y: size.height / 2)
            addChild(boardCamera)
            camera = boardCamera
        }
        installGestures(on: view)
        drawFelt()
        if let lastRendered {
            render(lastRendered)
        }
    }

    // MARK: - Zoom gestures

    private func installGestures(on view: SKView) {
        guard !gesturesInstalled else { return }
        gesturesInstalled = true

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        view.addGestureRecognizer(pinch)

        // Two-finger pan only — one finger stays reserved for tile taps.
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        view.addGestureRecognizer(pan)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        // Tile taps are handled in touchesBegan; never swallow them.
        doubleTap.cancelsTouchesInView = false
        view.addGestureRecognizer(doubleTap)
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard let view = view else { return }
        switch gesture.state {
        case .began:
            pinchStartScale = boardCamera.xScale
        case .changed, .ended:
            let newScale = min(max(pinchStartScale / max(gesture.scale, 0.01), minCameraScale), 1.0)
            // Rescale around the pinch point: convert it before and after the
            // scale change and shift the camera by the drift.
            let anchor = gesture.location(in: view)
            let before = convertPoint(fromView: anchor)
            boardCamera.setScale(newScale)
            let after = convertPoint(fromView: anchor)
            boardCamera.position.x += before.x - after.x
            boardCamera.position.y += before.y - after.y
            clampCamera()
        default:
            break
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view = view, boardCamera.xScale < 0.999 else { return }
        let translation = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        // Convert the view-space translation through the scene mapping so it
        // is exact under aspectFit and any camera scale.
        let location = gesture.location(in: view)
        let previous = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
        let delta = CGPoint(
            x: convertPoint(fromView: location).x - convertPoint(fromView: previous).x,
            y: convertPoint(fromView: location).y - convertPoint(fromView: previous).y
        )
        boardCamera.position.x -= delta.x
        boardCamera.position.y -= delta.y
        clampCamera()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard let view = view else { return }
        let scenePoint = convertPoint(fromView: gesture.location(in: view))
        // Double-tap on a hand tile is the select-and-discard gesture — the
        // zoom reset only claims double-taps on open felt.
        guard !nodes(at: scenePoint).contains(where: { $0.name?.hasPrefix("human_") == true }) else { return }
        let reset = SKAction.group([
            .scale(to: 1.0, duration: 0.22),
            .move(to: CGPoint(x: size.width / 2, y: size.height / 2), duration: 0.22),
        ])
        reset.timingMode = .easeOut
        boardCamera.run(reset)
    }

    /// Keeps the zoomed viewport inside the board; at scale 1 this pins the
    /// camera to dead center.
    private func clampCamera() {
        let halfVisibleW = size.width * boardCamera.xScale / 2
        let halfVisibleH = size.height * boardCamera.yScale / 2
        boardCamera.position.x = min(max(boardCamera.position.x, halfVisibleW), size.width - halfVisibleW)
        boardCamera.position.y = min(max(boardCamera.position.y, halfVisibleH), size.height - halfVisibleH)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard scene?.view != nil else { return }
        // Zoom anchors are meaningless across a resize — snap to full board.
        boardCamera.setScale(1)
        boardCamera.position = CGPoint(x: size.width / 2, y: size.height / 2)
        drawFelt()
        if !isBatchingViewportUpdate, let lastRendered {
            render(lastRendered)
        }
    }

    /// Board scale: ~1 on current iPhones, below 1 on smaller phones (so the
    /// 17-tile hand always fits — no floor), up to 1.6 on iPad. The 880×400
    /// reference is deliberately a touch larger than the 852×393 design so
    /// iPhone-class screens land at ≈0.99 and keep breathing room at the
    /// bezels. Every tile size, layout offset, and label font multiplies by
    /// this.
    private var bs: CGFloat {
        min(min(size.width / 880, size.height / 400), 1.6)
    }

    private func drawFelt() {
        feltLayer.removeAllChildren()
        let inset = SKShapeNode(rect: CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 16), cornerRadius: 18)
        inset.strokeColor = SKColor(red: 0.05, green: 0.2, blue: 0.14, alpha: 1)
        inset.lineWidth = 3
        inset.fillColor = SKColor(red: 0.11, green: 0.34, blue: 0.25, alpha: 1)
        feltLayer.addChild(inset)
    }

    // MARK: - Geometry

    private struct SeatFrame {
        var handCenter: CGPoint
        var meldCenter: CGPoint
        var riverOrigin: CGPoint
        var rotation: CGFloat
        var badgePosition: CGPoint
        /// Where the flower-count badge sits relative to the seat badge.
        var flowerOffset: CGVector
        /// Center of the player-name label — hand-placed in clear felt near
        /// the wind badge, clear of tiles, the flower badge, and the turn ring.
        var namePosition: CGPoint
    }

    /// Human (east) at the bottom; counterclockwise turn order runs
    /// bottom → right → top → left on screen. Badge spots are hand-placed per
    /// seat so the four info blocks never collide.
    private func frame(for seat: Seat) -> SeatFrame {
        let w = size.width
        let h = size.height
        let c = CGPoint(x: w / 2, y: h / 2)
        let s = bs // every offset is edge- or center-relative, scaled uniformly
        let safeLeft = viewportInsets.left + 12 * s
        let safeRight = w - viewportInsets.right - 12 * s
        // The SwiftUI toolbar occupies a 52 pt strip BELOW the top safe-area
        // inset — they stack (Stage Manager / Split View reintroduce a real
        // top inset in landscape); `max` would slide the top seat under the
        // chrome there. On bezel-less phones the inset is 0, so this is
        // identical to the old layout.
        let safeTop = h - (viewportInsets.top + 52) - 14 * s
        let safeBottom = viewportInsets.bottom + 12 * s
        let offset = seat.distance(after: localSeat) // 0 bottom, 1 right, 2 top, 3 left
        switch offset {
        case 0:
            return SeatFrame(
                handCenter: CGPoint(x: c.x, y: max(46 * s, safeBottom + humanTileSize.height / 2)),
                meldCenter: CGPoint(x: safeRight - 126 * s, y: max(112 * s, safeBottom + 70 * s)),
                riverOrigin: CGPoint(x: c.x - 90 * s, y: c.y - 64 * s),
                rotation: 0,
                badgePosition: CGPoint(x: 44 * s, y: 124 * s),
                flowerOffset: CGVector(dx: 42 * s, dy: 0),
                namePosition: CGPoint(x: 78 * s, y: 104 * s)
            )
        case 1:
            // River origin sits at c.y - 20, not symmetric with the left seat:
            // this seat's river column 0 is its lowest slot, and on short
            // (393 pt) landscape screens anything below that collides with the
            // human's 58 pt-tall hand row. Verified: col 0 must clear y ≈ 75.
            return SeatFrame(
                handCenter: CGPoint(x: safeRight - 12 * s, y: c.y),
                // Lift the full vertical set above the human hand. Four-tile
                // kangs need more clearance than a three-tile meld.
                meldCenter: CGPoint(x: safeRight - 52 * s, y: c.y - 62 * s),
                riverOrigin: CGPoint(x: c.x + 108 * s, y: c.y - 20 * s),
                rotation: .pi / 2,
                // Keep identity above the side meld lane. A fixed low badge
                // intersects the first exposed set on short landscape boards.
                badgePosition: CGPoint(x: safeRight - 46 * s, y: c.y + 20 * s),
                flowerOffset: CGVector(dx: -42 * s, dy: 0),
                namePosition: CGPoint(x: safeRight - 46 * s, y: c.y + 42 * s)
            )
        case 2:
            // Nudged away from center so the right seat's raised river keeps
            // clearance from this seat's row 0 late in a hand.
            return SeatFrame(
                handCenter: CGPoint(x: c.x, y: safeTop),
                meldCenter: CGPoint(x: safeLeft + 126 * s, y: safeTop - 38 * s),
                riverOrigin: CGPoint(x: c.x + 90 * s, y: c.y + 72 * s),
                rotation: .pi,
                badgePosition: CGPoint(x: c.x + 210 * s, y: safeTop - 16 * s),
                flowerOffset: CGVector(dx: 46 * s, dy: 0),
                namePosition: CGPoint(x: c.x + 210 * s, y: safeTop - 36 * s)
            )
        default:
            return SeatFrame(
                handCenter: CGPoint(x: safeLeft + 12 * s, y: c.y),
                meldCenter: CGPoint(x: safeLeft + 52 * s, y: c.y + 88 * s),
                riverOrigin: CGPoint(x: c.x - 108 * s, y: c.y + 56 * s),
                rotation: -.pi / 2,
                // The exposed-set lane grows rightward from meldCenter near
                // the top edge. Put this identity block below that lane and
                // inboard of the concealed backs instead of in its path.
                badgePosition: CGPoint(x: safeLeft + 46 * s, y: c.y - 54 * s),
                flowerOffset: CGVector(dx: 42 * s, dy: 0),
                namePosition: CGPoint(x: safeLeft + 46 * s, y: c.y - 32 * s)
            )
        }
    }

    private var humanTileSize: CGSize { CGSize(width: 44 * bs, height: 58 * bs) }
    private var backTileSize: CGSize { CGSize(width: 17 * bs, height: 23 * bs) }
    private var riverTileSize: CGSize { CGSize(width: 21 * bs, height: 28 * bs) }
    private var meldTileSize: CGSize { CGSize(width: 27 * bs, height: 36 * bs) }

    private func tileSprite(_ tile: Tile, size: CGSize, faceUp: Bool = true) -> SKSpriteNode {
        let sprite = SKSpriteNode(texture: faceUp ? TileArt.face(for: tile) : TileArt.back)
        sprite.size = size
        if faceUp {
            attachCornerIndex(to: sprite, tile: tile)
        }
        return sprite
    }

    /// Playing-card-style corner index (rank + suit glyph), a reading aid over
    /// the pictorial face. Deliberately a child node rather than baked into
    /// the TileArt texture: faces load by identity so real art can drop into
    /// the asset catalog later, and a baked-in numeral would be silently
    /// destroyed by that swap. The label inherits the tile's seat rotation and
    /// reads along the tile — simplest interpretation, flagged.
    private func attachCornerIndex(to sprite: SKSpriteNode, tile: Tile) {
        guard GameScene.showsTileIndices else { return }
        let label = SKLabelNode(text: tile.cornerIndex)
        label.fontName = "AvenirNext-Bold"
        label.fontSize = max(7, (sprite.size.height * 0.2).rounded())
        label.fontColor = SKColor(red: 0.16, green: 0.16, blue: 0.22, alpha: 0.92)
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .top
        label.position = CGPoint(x: -sprite.size.width / 2 + 2.5, y: sprite.size.height / 2 - 2)
        label.zPosition = 1
        sprite.addChild(label)
    }

    // MARK: - BoardRenderer

    func sync(_ state: GameState, selected: HandTileSlot?) {
        let previousSelection = selectedHandTile
        selectedHandTile = selected
        if lastRendered == state {
            guard previousSelection != selected else { return }
            // Selection changes only alter the human row. Rebuilding all four
            // hands, melds, rivers, and center labels made a simple tap do a
            // full-table render.
            PerformanceTrace.measure("Human Hand Render") {
                renderHand(state, seat: localSeat)
            }
            return
        }
        render(state)
        PerformanceTrace.firstBoardRendered()
    }

    func updateDisplay(_ display: BoardDisplay) {
        let changed = display.sortMode != sortMode || display.lastDiscard != lastSettledDiscard
            || display.drawnTileIndex != drawnTileIndex || display.coachTile != coachTile
        sortMode = display.sortMode
        lastSettledDiscard = display.lastDiscard
        drawnTileIndex = display.drawnTileIndex
        coachTile = display.coachTile
        speedMultiplier = display.speed.multiplier
        // SKNode.speed is a playback-rate multiplier: slow (1.6×) plays at
        // 1/1.6 rate. All transient animations live in effectsLayer.
        effectsLayer.speed = CGFloat(1 / speedMultiplier)
        // Re-render only on a standalone change (e.g. the sort control);
        // during play the follow-up sync/animate does the drawing.
        if changed, let lastRendered {
            render(lastRendered)
        }
    }

    func presentDeal(_ state: GameState) async {
        render(state)
        PerformanceTrace.firstBoardRendered()
        let total = PerformanceTrace.measure("Deal Scheduling") {
            staggerDealAnimation(from: state.dealer)
        }
        try? await Task.sleep(for: .seconds((total + 0.4) * speedMultiplier))
    }

    /// Staggered tile-in: every hand tile starts at the center, invisible, and
    /// pops out to its slot. Synchronous so `SKNode.run` binds to the
    /// fire-and-forget overload, not SpriteKit's async variant.
    private func staggerDealAnimation(from dealer: Seat) -> Double {
        var delay = 0.0
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for seat in dealOrder(from: dealer) {
            let layer = handLayers[seat.rawValue]
            for node in layer.children {
                let target = node.position
                node.position = layer.convert(center, from: self)
                node.alpha = 0
                node.setScale(0.4)
                // Hand-layer nodes are rebuilt every render, so a per-node
                // playback rate is safe (effectsLayer.speed doesn't cover them).
                node.speed = CGFloat(1 / speedMultiplier)
                node.run(.sequence([
                    .wait(forDuration: delay),
                    .group([
                        .fadeIn(withDuration: 0.16),
                        .scale(to: 1, duration: 0.16),
                        moveEased(to: target, duration: 0.2),
                    ]),
                ]))
                delay += 0.018
            }
        }
        return delay
    }

    private func dealOrder(from dealer: Seat) -> [Seat] {
        var order: [Seat] = []
        var seat = dealer
        for _ in 0..<4 {
            order.append(seat)
            seat = seat.next
        }
        return order
    }

    func animate(from old: GameState, to new: GameState, events: [GameEvent]) async {
        // A committed transition invalidates any tap selection; without this
        // the next render lifts a stale tile the view model no longer tracks.
        let discardedSlot = selectedHandTile
        selectedHandTile = nil
        var duration = 0.0
        for event in events {
            duration = max(duration, runAnimation(for: event, old: old, new: new, discardedSlot: discardedSlot))
        }
        if duration > 0 {
            try? await Task.sleep(for: .seconds(min(duration, 2.0) * speedMultiplier))
        }
        render(new)
    }

    /// Kicks off the transient animation for one event; returns its duration.
    private func runAnimation(
        for event: GameEvent,
        old: GameState,
        new: GameState,
        discardedSlot: HandTileSlot?
    ) -> Double {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        switch event {
        case .drew(let seat, let tile):
            let f = frame(for: seat)
            let isHuman = seat == localSeat
            let sprite = tileSprite(tile, size: isHuman ? humanTileSize : backTileSize, faceUp: isHuman)
            sprite.position = center
            sprite.zRotation = f.rotation
            sprite.alpha = 0
            effectsLayer.addChild(sprite)
            // The human's draw flies to the separated slot it will occupy
            // (updateDisplay has already run), so motion continuity points at
            // the new tile; a one-shot glow ring marks the arrival. The
            // persistent signal is the gap rendered by renderHand.
            let target = isHuman
                ? humanHandLayout(new[seat]).last.map { CGPoint(x: $0.x, y: f.handCenter.y) } ?? f.handCenter
                : f.handCenter
            sprite.run(.sequence([
                .group([.fadeIn(withDuration: 0.1), moveEased(to: target, duration: 0.28)]),
                .fadeOut(withDuration: 0.08),
                .removeFromParent(),
            ]))
            if isHuman {
                let ring = SKShapeNode(
                    rect: CGRect(x: -humanTileSize.width / 2 - 3, y: -humanTileSize.height / 2 - 3,
                                 width: humanTileSize.width + 6, height: humanTileSize.height + 6),
                    cornerRadius: 6
                )
                ring.strokeColor = SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.9)
                ring.lineWidth = 2.5
                ring.glowWidth = 3
                ring.fillColor = .clear
                ring.position = target
                ring.alpha = 0
                ring.zPosition = 5
                effectsLayer.addChild(ring)
                ring.run(.sequence([
                    .wait(forDuration: 0.3),
                    .fadeIn(withDuration: 0.1),
                    .wait(forDuration: 0.35),
                    .fadeOut(withDuration: 0.25),
                    .removeFromParent(),
                ]))
            }
            return isHuman ? 0.55 : 0.4

        case .discarded(let seat, let tile):
            showActionLabel(ActionPhrases.discards(seat: seat, tile: tile), near: seat, tile: tile)
            let f = frame(for: seat)
            // Discard spotlight: the tile leaves the hand at readable size,
            // holds upright above the discarder's river so the player has time
            // to register it, then shrinks into its slot. The turn loop awaits
            // this duration, so the hold is what buys the reading time.
            let slot = riverSlot(for: seat, index: new[seat].discards.count, pending: true)
            let stage = CGPoint(
                x: slot.x + (center.x - slot.x) * 0.35,
                y: slot.y + (center.y - slot.y) * 0.35
            )
            let stageSize = CGSize(width: 40 * bs, height: 53 * bs)
            let sprite = tileSprite(tile, size: stageSize)
            if seat == localSeat, let discardedSlot,
               let source = handLayers[seat.rawValue].childNode(withName: "human_\(discardedSlot.concealedIndex)") {
                sprite.position = effectsLayer.convert(source.position, from: handLayers[seat.rawValue])
                source.removeFromParent()
            } else {
                sprite.position = f.handCenter
                // Hide one opponent back while its face-up copy travels to the
                // river, avoiding a transient extra tile in the old hand.
                handLayers[seat.rawValue].children.last?.removeFromParent()
            }
            sprite.zRotation = 0 // upright while staged, whatever the seat
            sprite.zPosition = 30
            effectsLayer.addChild(sprite)
            let settleScale = riverTileSize.width / stageSize.width
            sprite.run(.sequence([
                moveEased(to: stage, duration: 0.3),
                .wait(forDuration: 0.8),
                .group([
                    moveEased(to: slot, duration: 0.3),
                    .scale(to: settleScale, duration: 0.3),
                    .rotate(toAngle: f.rotation, duration: 0.3),
                ]),
                .removeFromParent(),
            ]))
            return 1.5

        case .meldExposed(let seat, let meld), .kangDeclared(let seat, let meld):
            showActionLabel(ActionPhrases.melds(seat: seat, meld: meld), near: seat)
            let f = frame(for: seat)
            for (index, tile) in meld.tiles.enumerated() {
                let sprite = tileSprite(tile, size: meldTileSize)
                sprite.position = f.meldCenter
                sprite.zRotation = f.rotation
                sprite.xScale = 0
                effectsLayer.addChild(sprite)
                sprite.run(.sequence([
                    .wait(forDuration: Double(index) * 0.06),
                    .scaleX(to: 1, duration: 0.18),
                    .wait(forDuration: 0.3),
                    .fadeOut(withDuration: 0.1),
                    .removeFromParent(),
                ]))
            }
            return 0.6

        case .flowerRevealed(let seat):
            showActionLabel(ActionPhrases.drawsFlower(seat: seat), near: seat)
            let f = frame(for: seat)
            let sprite = SKSpriteNode(texture: TileArt.flower)
            sprite.size = meldTileSize
            attachCornerIndex(to: sprite, tile: .bonus(0))
            sprite.position = f.handCenter
            sprite.zRotation = f.rotation
            effectsLayer.addChild(sprite)
            sprite.run(.sequence([
                .group([
                    .moveBy(x: 0, y: seat == localSeat ? 60 : -40, duration: 0.4),
                    .scale(to: 1.5, duration: 0.4),
                ]),
                .fadeOut(withDuration: 0.2),
                .removeFromParent(),
            ]))
            return 0.6

        case .won(let seat, _):
            celebrateWin(at: seat, state: new)
            return 1.2

        case .wallExhausted:
            let label = SKLabelNode(text: "Wall exhausted — draw")
            label.fontName = "AvenirNext-Bold"
            label.fontSize = 24 * bs
            label.fontColor = .white
            label.position = center
            label.alpha = 0
            effectsLayer.addChild(label)
            label.run(.sequence([.fadeIn(withDuration: 0.3), .wait(forDuration: 1.0)]))
            return 1.0

        case .kangRobWindowOpened(let tile, let by):
            // The rob window's board presence: name the declarer (the pung
            // itself also pulses via renderMelds while the phase is open).
            showActionLabel(ActionPhrases.upgradesKang(seat: by, tile: tile), near: by, tile: tile)
            return 0.6

        case .kangRobbed(let tile, let by, let winner):
            // The stolen fourth tile travels declarer → winner ahead of the
            // win celebration, so the theft reads as motion, not a vanish.
            showActionLabel(ActionPhrases.robbedKang(winner: winner, from: by), near: winner, tile: tile)
            let from = frame(for: by)
            let to = frame(for: winner)
            let sprite = tileSprite(tile, size: CGSize(width: 40 * bs, height: 53 * bs))
            sprite.position = from.meldCenter
            sprite.zPosition = 30
            effectsLayer.addChild(sprite)
            sprite.run(.sequence([
                .wait(forDuration: 0.15),
                moveEased(to: to.handCenter, duration: 0.45),
                .fadeOut(withDuration: 0.15),
                .removeFromParent(),
            ]))
            return 0.8

        case .claimWindowOpened, .responded, .discardSettled, .turnAdvanced:
            return 0
        }
    }

    /// Floating "Marlon discards 5 Balls" label near the acting seat — with
    /// the tile's face inline when one is given — faded out after ~2.7 s.
    /// Exactly one lives at a time — a new label removes the current one
    /// (replace, don't queue) so rapid bot turns never overlap.
    private func showActionLabel(_ text: String, near seat: Seat, tile: Tile? = nil) {
        actionLabel?.removeFromParent()

        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let label = SKLabelNode(text: text)
        label.fontName = "AvenirNext-DemiBold"
        label.fontSize = 10 * bs
        label.fontColor = .white
        label.verticalAlignmentMode = .center

        let miniSize = CGSize(width: 12 * bs, height: 16 * bs)
        let miniSpacing: CGFloat = tile != nil ? miniSize.width + 5 : 0
        let padding = CGSize(width: 16 * bs, height: 4 * bs)
        let contentWidth = label.frame.width + miniSpacing + padding.width
        let contentHeight = max(label.frame.height + padding.height, tile != nil ? miniSize.height + 4 : 0)
        let background = SKShapeNode(
            rect: CGRect(x: -contentWidth / 2, y: -contentHeight / 2,
                         width: contentWidth, height: contentHeight),
            cornerRadius: 10
        )
        background.fillColor = SKColor(white: 0, alpha: 0.6)
        background.strokeColor = .clear
        if let tile {
            // The actual tile face inside the bubble: reading the art beats
            // parsing words at a glance.
            let mini = tileSprite(tile, size: miniSize)
            mini.position = CGPoint(x: -contentWidth / 2 + padding.width / 2 + miniSize.width / 2, y: 0)
            background.addChild(mini)
            label.position.x = miniSpacing / 2
        }
        background.addChild(label)
        // Use one compact toast rail between the toolbar and top hand.
        // Seat-relative labels
        // eventually collide with exposed sets and identity blocks as hands
        // grow; a stable location is easier to find and read.
        // The safe-area inset and the 52 pt toolbar strip STACK (SwiftUI lays
        // the chrome out below the inset), and the rail hangs just below the
        // chrome so it never slides under the toolbar chips at any scale.
        let chromeBottom = size.height - (viewportInsets.top + 52)
        background.position = CGPoint(x: center.x, y: chromeBottom - contentHeight / 2 - 4 * bs)
        background.zPosition = 40
        background.alpha = 0
        effectsLayer.addChild(background)
        actionLabel = background

        background.run(.sequence([
            .fadeIn(withDuration: 0.12),
            .wait(forDuration: 2.4),
            .fadeOut(withDuration: 0.3),
            .removeFromParent(),
        ]))
    }

    /// Reduce Motion: looping pulses become a steady highlight and the win
    /// burst is skipped. Read live so a Settings change applies next render.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Runs a looping attention pulse, or — under Reduce Motion — applies its
    /// steady end state instead so the highlight is still visible.
    private func pulse(_ node: SKNode, _ action: SKAction, still: (SKNode) -> Void) {
        if reduceMotion {
            still(node)
        } else {
            node.run(.repeatForever(action))
        }
    }

    private func celebrateWin(at seat: Seat, state: GameState) {
        guard !reduceMotion else { return }
        let f = frame(for: seat)
        // Pulse the winner's hand and shower simple sparkles.
        let pulse = SKAction.sequence([.scale(to: 1.08, duration: 0.18), .scale(to: 1.0, duration: 0.18)])
        handLayers[seat.rawValue].run(.repeat(pulse, count: 3))
        meldLayers[seat.rawValue].run(.repeat(pulse, count: 3))
        for index in 0..<24 {
            let spark = SKShapeNode(circleOfRadius: 3)
            spark.fillColor = index % 2 == 0 ? SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 1) : .white
            spark.strokeColor = .clear
            spark.position = f.handCenter
            effectsLayer.addChild(spark)
            let dx = CGFloat.random(in: -140...140)
            let dy = CGFloat.random(in: 40...170)
            spark.run(.sequence([
                .wait(forDuration: Double(index) * 0.02),
                .group([
                    .moveBy(x: dx, y: seat == localSeat ? dy : -dy, duration: 0.9),
                    .fadeOut(withDuration: 0.9),
                ]),
                .removeFromParent(),
            ]))
        }
    }

    // MARK: - Static rendering

    private func render(_ state: GameState) {
        PerformanceTrace.measure("Board Render") {
            lastRendered = state
            guard scene?.view != nil else { return }
            for seat in Seat.allCases {
                renderHand(state, seat: seat)
                renderMelds(state, seat: seat)
                renderRiver(state, seat: seat)
            }
            renderCenter(state)
        }
    }

    private func renderHand(_ state: GameState, seat: Seat) {
        let layer = handLayers[seat.rawValue]
        layer.removeAllChildren()
        let f = frame(for: seat)
        let player = state[seat]

        if seat == localSeat {
            // Display-ordered by the user's sort mode; re-applied on every
            // render so draws/claims/flower replacements never drift out of
            // order. The just-drawn tile sits apart after a gap on the right
            // (mahjong-client convention) until the turn ends. Selection lifts
            // the tile.
            var coachMarkedOne = false
            for positioned in humanHandLayout(player) {
                let slot = positioned.slot
                let sprite = tileSprite(slot.tile, size: humanTileSize)
                sprite.position = CGPoint(x: positioned.x, y: f.handCenter.y)
                sprite.name = "human_\(slot.concealedIndex)"
                if slot == selectedHandTile {
                    // Lift-and-snap: eased pop instead of teleporting up.
                    let lift = SKAction.moveBy(x: 0, y: 16, duration: 0.09)
                    lift.timingMode = .easeOut
                    sprite.run(lift)
                    sprite.zPosition = 1
                }
                // Coach suggestion: teal pulsing ring, deliberately a different
                // color language from the gold selection/marker accents.
                if slot.tile == coachTile, !coachMarkedOne {
                    coachMarkedOne = true
                    let ring = SKShapeNode(
                        rect: CGRect(x: -humanTileSize.width / 2 - 2.5, y: -humanTileSize.height / 2 - 2.5,
                                     width: humanTileSize.width + 5, height: humanTileSize.height + 5),
                        cornerRadius: 6
                    )
                    ring.strokeColor = SKColor(red: 0.25, green: 0.85, blue: 0.8, alpha: 0.95)
                    ring.lineWidth = 2.5
                    ring.glowWidth = 2
                    ring.fillColor = .clear
                    ring.zPosition = 2
                    pulse(ring, .sequence([
                        .fadeAlpha(to: 0.45, duration: 0.55),
                        .fadeAlpha(to: 1.0, duration: 0.55),
                    ])) { _ in }
                    sprite.addChild(ring)
                }
                layer.addChild(sprite)
            }
        } else {
            let count = player.concealed.count
            let isSideHand = abs(sin(f.rotation)) > 0.9
            let center: CGPoint
            let step: CGFloat
            if isSideHand, count > 1 {
                // A fixed 19pt pitch makes 16–17 backs taller than the usable
                // landscape board, so the lowest side tile lands on top of the
                // human hand. Bound the side row between the human hand and
                // the top opponent, compressing its pitch only as much as the
                // current screen requires.
                let humanFrame = frame(for: localSeat)
                let topSeat = localSeat.next.next
                let topFrame = frame(for: topSeat)
                let lowerCenter = humanFrame.handCenter.y
                    + humanTileSize.height / 2
                    + 8 * bs
                    + backTileSize.width / 2
                let upperCenter = topFrame.handCenter.y
                    - backTileSize.height / 2
                    - 8 * bs
                    - backTileSize.width / 2
                let usableSpan = max(0, upperCenter - lowerCenter)
                step = min(backTileSize.width + 2, usableSpan / CGFloat(count - 1))
                center = CGPoint(x: f.handCenter.x, y: (lowerCenter + upperCenter) / 2)
            } else {
                step = backTileSize.width + 2
                center = f.handCenter
            }
            for index in 0..<count {
                let sprite = tileSprite(.bonus(0), size: backTileSize, faceUp: false)
                let along = CGFloat(index) - CGFloat(count - 1) / 2
                sprite.position = position(from: center, rotation: f.rotation, offset: along * step)
                sprite.zRotation = f.rotation
                layer.addChild(sprite)
            }
        }
    }

    /// Display order + x-position for each tile in the human's hand row: the
    /// sorted hand, then (if held) the just-drawn tile after a gap. One
    /// instance is pulled by identity, so a duplicate of the drawn tile still
    /// sorts normally. When the row would overrun the screen (kang hands hold
    /// 18+ tiles), the step shrinks so tiles overlap like a fanned hand — the
    /// top-left corner indices stay readable — instead of clipping at the
    /// bezels.
    private func humanHandLayout(_ player: Player) -> [(slot: HandTileSlot, x: CGFloat)] {
        let slots = HandPresentation.slots(
            concealed: player.concealed,
            drawnIndex: drawnTileIndex,
            sortMode: sortMode
        )
        let hasSeparatedDraw = slots.last?.isDrawn == true
        let gap: CGFloat = hasSeparatedDraw ? drawnTileGap : 0
        let available = size.width - 32 * bs - gap - humanTileSize.width
        let step = min(
            humanTileSize.width + 3,
            slots.count > 1 ? available / CGFloat(slots.count - 1) : humanTileSize.width + 3
        )
        let start = frame(for: localSeat).handCenter.x - (step * CGFloat(slots.count - 1) + gap) / 2
        return slots.enumerated().map { index, slot in
            let extra = (hasSeparatedDraw && index == slots.count - 1) ? gap : 0
            return (slot, start + step * CGFloat(index) + extra)
        }
    }

    /// Distributes points along a seat's table edge, respecting rotation.
    private func position(from center: CGPoint, rotation: CGFloat, offset: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(rotation) * offset, y: center.y + sin(rotation) * offset)
    }

    private func renderMelds(_ state: GameState, seat: Seat) {
        let layer = meldLayers[seat.rawValue]
        layer.removeAllChildren()
        let f = frame(for: seat)
        let tileStep = meldTileSize.width + 2
        var placements: [(tile: Tile, exposed: Bool, offset: CGFloat)] = []
        var cursor: CGFloat = 0
        for (meldIndex, meld) in state[seat].melds.enumerated() {
            for tile in meld.tiles {
                placements.append((tile, meld.isExposed, cursor))
                cursor += tileStep
            }
            if meldIndex < state[seat].melds.count - 1 {
                cursor += 8
            }
        }
        guard let finalOffset = placements.last?.offset else { return }

        // Preserve the original presentation: all exposed sets form one
        // continuous edge-aligned strip, with a small gap between sets. Long
        // strips compress their pitch just enough to stay inside the space
        // between adjacent players instead of wrapping into a crosshatched
        // grid at the bottom-right corner.
        var origin = f.meldCenter
        let scale: CGFloat
        let isSideSeat = abs(sin(f.rotation)) > 0.9
        if isSideSeat {
            let bottomFrame = frame(for: localSeat)
            let topFrame = frame(for: localSeat.next.next)
            let sideTileHalfHeight = meldTileSize.width / 2
            let lowerCenter = bottomFrame.meldCenter.y
                + meldTileSize.height / 2
                + 8 * bs
                + sideTileHalfHeight
            let upperCenter = topFrame.handCenter.y
                - backTileSize.height / 2
                - 8 * bs
                - sideTileHalfHeight
            let available = max(0, upperCenter - lowerCenter)
            scale = finalOffset > 0 ? min(1, available / finalOffset) : 1
            origin.y = sin(f.rotation) > 0 ? lowerCenter : upperCenter
        } else {
            let safeLeft = viewportInsets.left + 12 * bs + meldTileSize.width / 2
            let safeRight = size.width - viewportInsets.right - 12 * bs - meldTileSize.width / 2
            let available = cos(f.rotation) > 0
                ? max(0, safeRight - origin.x)
                : max(0, origin.x - safeLeft)
            scale = finalOffset > 0 ? min(1, available / finalOffset) : 1
        }

        // While a rob window is open, the pung being upgraded pulses — the
        // fourth tile is still in the declarer's hand, so this is the only
        // board object the prompt can point at.
        var robTile: Tile?
        if case .awaitingKangRob(let tile, let by, _) = state.phase, by == seat {
            robTile = tile
        }

        // A concealed kang is hidden information: every other seat sees four
        // tile backs (FR-UX-02). Only the owner sees the faces, tinted darker
        // so the strip still reads as "concealed" from their own side.
        let ownerView = seat == localSeat
        for placement in placements {
            let sprite = tileSprite(placement.tile, size: meldTileSize, faceUp: placement.exposed || ownerView)
            sprite.position = position(
                from: origin,
                rotation: f.rotation,
                offset: placement.offset * scale
            )
            sprite.zRotation = f.rotation
            if !placement.exposed, ownerView {
                sprite.color = .black
                sprite.colorBlendFactor = 0.18 // concealed kang reads darker
            }
            if placement.tile == robTile {
                sprite.zPosition = 2
                pulse(sprite, .sequence([
                    .colorize(with: SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 1), colorBlendFactor: 0.55, duration: 0.4),
                    .colorize(withColorBlendFactor: 0, duration: 0.4),
                ])) { node in
                    (node as? SKSpriteNode)?.color = SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 1)
                    (node as? SKSpriteNode)?.colorBlendFactor = 0.4
                }
            }
            layer.addChild(sprite)
        }
    }

    private func riverSlot(for seat: Seat, index: Int, pending: Bool = false) -> CGPoint {
        let f = frame(for: seat)
        // Narrower rows (6, was 7) keep each seat's river a compact block that
        // stays in its own quadrant. With four rivers pinwheeled around the
        // center label on a short landscape board, a wide row sprawls into the
        // neighbours; 6 columns of the smaller river tile reads as one tidy pile.
        let perRow = 6
        let slot = pending ? max(index - 1, 0) : index
        let row = slot / perRow
        let column = slot % perRow
        let stepX = riverTileSize.width + 2
        let stepY = riverTileSize.height + 2
        let along = (CGFloat(column) - CGFloat(perRow - 1) / 2) * stepX
        // Rows stack toward the table center.
        let inward = CGFloat(row) * stepY
        let dx = cos(f.rotation) * along - sin(f.rotation) * -inward
        let dy = sin(f.rotation) * along + cos(f.rotation) * -inward
        return CGPoint(x: f.riverOrigin.x + dx, y: f.riverOrigin.y + dy)
    }

    private func renderRiver(_ state: GameState, seat: Seat) {
        let layer = riverLayers[seat.rawValue]
        layer.removeAllChildren()
        let f = frame(for: seat)
        for (index, tile) in state[seat].discards.enumerated() {
            let sprite = tileSprite(tile, size: riverTileSize)
            sprite.position = riverSlot(for: seat, index: index)
            sprite.zRotation = f.rotation
            // Persistent marker on the newest settled discard board-wide:
            // enlarged + outlined until the next discard replaces it.
            if lastSettledDiscard == DiscardRef(seat: seat, index: index) {
                sprite.setScale(1.14)
                sprite.zPosition = 2
                let outline = SKShapeNode(
                    rect: CGRect(x: -riverTileSize.width / 2 - 1.5, y: -riverTileSize.height / 2 - 1.5,
                                 width: riverTileSize.width + 3, height: riverTileSize.height + 3),
                    cornerRadius: 4
                )
                outline.strokeColor = SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.95)
                outline.lineWidth = 2
                outline.glowWidth = 2
                outline.fillColor = .clear
                outline.zPosition = 2
                sprite.addChild(outline)
            }
            layer.addChild(sprite)
        }
        // The pending discard sits highlighted at the end of the river.
        if case .awaitingClaims(let discard, let by, _) = state.phase, by == seat {
            let sprite = tileSprite(discard, size: riverTileSize)
            sprite.position = riverSlot(for: seat, index: state[seat].discards.count)
            sprite.zRotation = f.rotation
            pulse(sprite, .sequence([
                .colorize(with: .yellow, colorBlendFactor: 0.35, duration: 0.4),
                .colorize(withColorBlendFactor: 0, duration: 0.4),
            ])) { node in
                (node as? SKSpriteNode)?.color = .yellow
                (node as? SKSpriteNode)?.colorBlendFactor = 0.3
            }
            layer.addChild(sprite)
        }
    }

    private func renderCenter(_ state: GameState) {
        infoLayer.removeAllChildren()
        let center = CGPoint(x: size.width / 2, y: size.height / 2)

        let windNames: [Seat: String] = [.east: "East", .south: "South", .west: "West", .north: "North"]
        let roundLabel = SKLabelNode(text: "\(windNames[state.roundWind] ?? "") Round")
        roundLabel.fontName = "AvenirNext-Bold"
        roundLabel.fontSize = 15 * bs
        roundLabel.fontColor = SKColor(white: 1, alpha: 0.85)
        roundLabel.position = CGPoint(x: center.x, y: center.y + 14 * bs)
        infoLayer.addChild(roundLabel)

        let wallLabel = SKLabelNode(text: "Wall \(state.wall.count)")
        wallLabel.fontName = "AvenirNext-Medium"
        wallLabel.fontSize = 13 * bs
        wallLabel.fontColor = SKColor(white: 1, alpha: 0.65)
        wallLabel.position = CGPoint(x: center.x, y: center.y - 6 * bs)
        infoLayer.addChild(wallLabel)

        for seat in Seat.allCases {
            let f = frame(for: seat)
            let windLetters: [Seat: String] = [.east: "E", .south: "S", .west: "W", .north: "N"]
            var text = windLetters[seat] ?? ""
            if seat == state.dealer { text += " ●" }
            let badge = SKLabelNode(text: text)
            badge.fontName = "AvenirNext-Bold"
            badge.fontSize = 15 * bs
            badge.fontColor = seat == state.turn
                ? SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 1)
                : SKColor(white: 1, alpha: 0.55)
            badge.position = f.badgePosition
            infoLayer.addChild(badge)

            // Player name beside the wind badge, single-line and ellipsized so
            // a long name never wraps ("Marlonlong" → "Marlon…").
            let nameLabel = SKLabelNode(text: truncatedText(
                SeatNames.name(for: seat),
                fontName: "AvenirNext-DemiBold",
                fontSize: 12 * bs,
                maxWidth: 80 * bs
            ))
            nameLabel.fontName = "AvenirNext-DemiBold"
            nameLabel.fontSize = 12 * bs
            nameLabel.fontColor = seat == state.turn
                ? SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 1)
                : SKColor(white: 1, alpha: 0.7)
            nameLabel.verticalAlignmentMode = .center
            nameLabel.horizontalAlignmentMode = .center
            nameLabel.position = f.namePosition
            infoLayer.addChild(nameLabel)

            let flowers = state[seat].flowerCount
            if flowers > 0 {
                let flowerBadge = SKLabelNode(text: "花×\(flowers)")
                flowerBadge.fontName = "AvenirNext-Medium"
                flowerBadge.fontSize = 12 * bs
                flowerBadge.fontColor = SKColor(red: 1, green: 0.62, blue: 0.66, alpha: 1)
                flowerBadge.verticalAlignmentMode = .baseline
                flowerBadge.position = CGPoint(
                    x: f.badgePosition.x + f.flowerOffset.dx,
                    y: f.badgePosition.y + f.flowerOffset.dy
                )
                infoLayer.addChild(flowerBadge)
            }

            // Current-turn highlight: a pulsing ring around the acting seat's badge.
            let isFinished = if case .finished = state.phase { true } else { false }
            if seat == state.turn, !isFinished {
                let ring = SKShapeNode(circleOfRadius: 15 * bs)
                ring.strokeColor = SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.9)
                ring.lineWidth = 2.5
                ring.position = CGPoint(x: f.badgePosition.x, y: f.badgePosition.y + 5 * bs)
                pulse(ring, .sequence([
                    .scale(to: 1.2, duration: 0.5),
                    .scale(to: 1.0, duration: 0.5),
                ])) { node in
                    (node as? SKShapeNode)?.lineWidth = 3.5
                }
                infoLayer.addChild(ring)
            }
        }
    }

    // MARK: - Touch handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)
        let tapped = nodes(at: location)
        for node in tapped {
            guard let name = node.name, name.hasPrefix("human_") else { continue }
            guard let index = Int(name.dropFirst("human_".count)),
                  let state = lastRendered,
                  state[localSeat].concealed.indices.contains(index) else { continue }
            onTileTapped?(HandTileSlot(
                concealedIndex: index,
                tile: state[localSeat].concealed[index],
                isDrawn: index == drawnTileIndex
            ))
            return
        }
    }

    // MARK: - Helpers

    private func moveEased(to point: CGPoint, duration: TimeInterval) -> SKAction {
        let action = SKAction.move(to: point, duration: duration)
        action.timingMode = .easeOut
        return action
    }

    /// SKLabelNode doesn't ellipsize, so trim characters and append `…` until
    /// the measured width fits `maxWidth`. Only a handful of labels per render,
    /// so the throwaway measuring node is cheap.
    private func truncatedText(_ text: String, fontName: String, fontSize: CGFloat, maxWidth: CGFloat) -> String {
        let measure = SKLabelNode(text: text)
        measure.fontName = fontName
        measure.fontSize = fontSize
        if measure.frame.width <= maxWidth { return text }
        var trimmed = text
        while !trimmed.isEmpty {
            trimmed.removeLast()
            measure.text = trimmed + "…"
            if measure.frame.width <= maxWidth { return trimmed + "…" }
        }
        return "…"
    }
}

private extension UIEdgeInsets {
    func approximatelyEquals(_ other: UIEdgeInsets, tolerance: CGFloat = 0.5) -> Bool {
        abs(top - other.top) <= tolerance
            && abs(left - other.left) <= tolerance
            && abs(bottom - other.bottom) <= tolerance
            && abs(right - other.right) <= tolerance
    }
}

// The view model talks to the scene through this protocol only.
extension GameScene: BoardRenderer {}
