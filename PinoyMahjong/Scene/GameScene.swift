import SpriteKit
import MahjongCore

/// Pure renderer for the board. Holds NO authoritative game state — the view
/// model owns `GameState`; the scene only receives committed states to draw
/// and (old → new) transitions to animate. `lastRendered` below is a render
/// cache for relayout on resize, never a source of truth.
final class GameScene: SKScene {

    /// Human tile taps route back to the view model; the scene decides nothing.
    var onTileTapped: ((Tile) -> Void)?

    private var lastRendered: GameState?
    private var selectedTile: Tile?

    private let humanSeat: Seat = .east

    // Layer per concern so sync can rebuild each cheaply.
    private let feltLayer = SKNode()
    private let handLayers: [SKNode] = Seat.allCases.map { _ in SKNode() }
    private let meldLayers: [SKNode] = Seat.allCases.map { _ in SKNode() }
    private let riverLayers: [SKNode] = Seat.allCases.map { _ in SKNode() }
    private let infoLayer = SKNode()
    private let effectsLayer = SKNode()

    // MARK: - Scene lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.09, green: 0.30, blue: 0.22, alpha: 1)
        scaleMode = .resizeFill
        addChild(feltLayer)
        for layer in handLayers + meldLayers + riverLayers {
            addChild(layer)
        }
        addChild(infoLayer)
        addChild(effectsLayer)
        drawFelt()
        if let lastRendered {
            render(lastRendered)
        }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard scene?.view != nil else { return }
        drawFelt()
        if let lastRendered {
            render(lastRendered)
        }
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
    }

    /// Human (east) at the bottom; counterclockwise turn order runs
    /// bottom → right → top → left on screen. Badge spots are hand-placed per
    /// seat so the four info blocks never collide.
    private func frame(for seat: Seat) -> SeatFrame {
        let w = size.width
        let h = size.height
        let c = CGPoint(x: w / 2, y: h / 2)
        let offset = seat.distance(after: humanSeat) // 0 bottom, 1 right, 2 top, 3 left
        switch offset {
        case 0:
            return SeatFrame(
                handCenter: CGPoint(x: c.x, y: 46),
                meldCenter: CGPoint(x: w - 150, y: 112),
                riverOrigin: CGPoint(x: c.x - 90, y: c.y - 64),
                rotation: 0,
                badgePosition: CGPoint(x: 44, y: 124),
                flowerOffset: CGVector(dx: 42, dy: 0)
            )
        case 1:
            return SeatFrame(
                handCenter: CGPoint(x: w - 26, y: c.y),
                meldCenter: CGPoint(x: w - 66, y: c.y - 130),
                riverOrigin: CGPoint(x: c.x + 108, y: c.y - 56),
                rotation: .pi / 2,
                badgePosition: CGPoint(x: w - 60, y: 158),
                flowerOffset: CGVector(dx: 0, dy: -20)
            )
        case 2:
            return SeatFrame(
                handCenter: CGPoint(x: c.x, y: h - 26),
                meldCenter: CGPoint(x: 150, y: h - 70),
                riverOrigin: CGPoint(x: c.x + 90, y: c.y + 64),
                rotation: .pi,
                badgePosition: CGPoint(x: c.x + 210, y: h - 44),
                flowerOffset: CGVector(dx: 46, dy: 0)
            )
        default:
            return SeatFrame(
                handCenter: CGPoint(x: 26, y: c.y),
                meldCenter: CGPoint(x: 66, y: c.y + 130),
                riverOrigin: CGPoint(x: c.x - 108, y: c.y + 56),
                rotation: -.pi / 2,
                badgePosition: CGPoint(x: 116, y: h - 44),
                flowerOffset: CGVector(dx: 46, dy: 0)
            )
        }
    }

    private var humanTileSize: CGSize { CGSize(width: 44, height: 58) }
    private var backTileSize: CGSize { CGSize(width: 17, height: 23) }
    private var riverTileSize: CGSize { CGSize(width: 25, height: 33) }
    private var meldTileSize: CGSize { CGSize(width: 27, height: 36) }

    private func tileSprite(_ tile: Tile, size: CGSize, faceUp: Bool = true) -> SKSpriteNode {
        let sprite = SKSpriteNode(texture: faceUp ? TileArt.face(for: tile) : TileArt.back)
        sprite.size = size
        return sprite
    }

    // MARK: - BoardRenderer

    func sync(_ state: GameState, selected: Tile?) {
        selectedTile = selected
        render(state)
    }

    func presentDeal(_ state: GameState) async {
        render(state)
        let total = staggerDealAnimation(from: state.dealer)
        try? await Task.sleep(for: .seconds(total + 0.4))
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
        selectedTile = nil
        var duration = 0.0
        for event in events {
            duration = max(duration, runAnimation(for: event, old: old, new: new))
        }
        if duration > 0 {
            try? await Task.sleep(for: .seconds(min(duration, 1.4)))
        }
        render(new)
    }

    /// Kicks off the transient animation for one event; returns its duration.
    private func runAnimation(for event: GameEvent, old: GameState, new: GameState) -> Double {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        switch event {
        case .drew(let seat, let tile):
            let f = frame(for: seat)
            let isHuman = seat == humanSeat
            let sprite = tileSprite(tile, size: isHuman ? humanTileSize : backTileSize, faceUp: isHuman)
            sprite.position = center
            sprite.zRotation = f.rotation
            sprite.alpha = 0
            effectsLayer.addChild(sprite)
            sprite.run(.sequence([
                .group([.fadeIn(withDuration: 0.1), moveEased(to: f.handCenter, duration: 0.28)]),
                .fadeOut(withDuration: 0.08),
                .removeFromParent(),
            ]))
            return 0.4

        case .discarded(let seat, let tile):
            let f = frame(for: seat)
            let sprite = tileSprite(tile, size: riverTileSize)
            sprite.position = f.handCenter
            sprite.zRotation = f.rotation
            effectsLayer.addChild(sprite)
            let slot = riverSlot(for: seat, index: new[seat].discards.count, pending: true)
            sprite.run(.sequence([
                .group([
                    moveEased(to: slot, duration: 0.32),
                    .rotate(toAngle: f.rotation, duration: 0.32),
                    .scale(to: 1.15, duration: 0.16),
                ]),
                .scale(to: 1.0, duration: 0.1),
                .wait(forDuration: 0.35),
                .removeFromParent(),
            ]))
            return 0.45

        case .meldExposed(let seat, let meld), .kangDeclared(let seat, let meld):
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
            let f = frame(for: seat)
            let sprite = SKSpriteNode(texture: TileArt.flower)
            sprite.size = meldTileSize
            sprite.position = f.handCenter
            sprite.zRotation = f.rotation
            effectsLayer.addChild(sprite)
            sprite.run(.sequence([
                .group([
                    .moveBy(x: 0, y: seat == humanSeat ? 60 : -40, duration: 0.4),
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
            label.fontSize = 24
            label.fontColor = .white
            label.position = center
            label.alpha = 0
            effectsLayer.addChild(label)
            label.run(.sequence([.fadeIn(withDuration: 0.3), .wait(forDuration: 1.0)]))
            return 1.0

        case .claimWindowOpened, .responded, .discardSettled, .turnAdvanced:
            return 0
        }
    }

    private func celebrateWin(at seat: Seat, state: GameState) {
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
                    .moveBy(x: dx, y: seat == humanSeat ? dy : -dy, duration: 0.9),
                    .fadeOut(withDuration: 0.9),
                ]),
                .removeFromParent(),
            ]))
        }
    }

    // MARK: - Static rendering

    private func render(_ state: GameState) {
        lastRendered = state
        guard scene?.view != nil else { return }
        for seat in Seat.allCases {
            renderHand(state, seat: seat)
            renderMelds(state, seat: seat)
            renderRiver(state, seat: seat)
        }
        renderCenter(state)
    }

    private func renderHand(_ state: GameState, seat: Seat) {
        let layer = handLayers[seat.rawValue]
        layer.removeAllChildren()
        let f = frame(for: seat)
        let player = state[seat]

        if seat == humanSeat {
            // Auto-sorted for readability; selection lifts the tile.
            let tiles = player.concealed.sorted()
            let step = humanTileSize.width + 3
            let start = f.handCenter.x - step * CGFloat(tiles.count - 1) / 2
            var liftedOne = false
            for (index, tile) in tiles.enumerated() {
                let sprite = tileSprite(tile, size: humanTileSize)
                sprite.position = CGPoint(x: start + step * CGFloat(index), y: f.handCenter.y)
                sprite.name = "human_\(tile.notation)_\(index)"
                if tile == selectedTile, !liftedOne {
                    liftedOne = true
                    // Lift-and-snap: eased pop instead of teleporting up.
                    let lift = SKAction.moveBy(x: 0, y: 16, duration: 0.09)
                    lift.timingMode = .easeOut
                    sprite.run(lift)
                    sprite.zPosition = 1
                }
                layer.addChild(sprite)
            }
        } else {
            let step = backTileSize.width + 2
            let count = player.concealed.count
            for index in 0..<count {
                let sprite = tileSprite(.bonus(0), size: backTileSize, faceUp: false)
                let along = CGFloat(index) - CGFloat(count - 1) / 2
                sprite.position = position(from: f.handCenter, rotation: f.rotation, offset: along * step)
                sprite.zRotation = f.rotation
                layer.addChild(sprite)
            }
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
        let step = meldTileSize.width + 2
        var cursor: CGFloat = 0
        for meld in state[seat].melds {
            for tile in meld.tiles {
                let sprite = tileSprite(tile, size: meldTileSize)
                sprite.position = position(from: f.meldCenter, rotation: f.rotation, offset: cursor)
                sprite.zRotation = f.rotation
                if !meld.isExposed {
                    sprite.color = .black
                    sprite.colorBlendFactor = 0.18 // concealed kang reads darker
                }
                layer.addChild(sprite)
                cursor += step
            }
            cursor += 8
        }
    }

    private func riverSlot(for seat: Seat, index: Int, pending: Bool = false) -> CGPoint {
        let f = frame(for: seat)
        let perRow = 7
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
            layer.addChild(sprite)
        }
        // The pending discard sits highlighted at the end of the river.
        if case .awaitingClaims(let discard, let by, _) = state.phase, by == seat {
            let sprite = tileSprite(discard, size: riverTileSize)
            sprite.position = riverSlot(for: seat, index: state[seat].discards.count)
            sprite.zRotation = f.rotation
            sprite.run(.repeatForever(.sequence([
                .colorize(with: .yellow, colorBlendFactor: 0.35, duration: 0.4),
                .colorize(withColorBlendFactor: 0, duration: 0.4),
            ])))
            layer.addChild(sprite)
        }
    }

    private func renderCenter(_ state: GameState) {
        infoLayer.removeAllChildren()
        let center = CGPoint(x: size.width / 2, y: size.height / 2)

        let windNames: [Seat: String] = [.east: "East", .south: "South", .west: "West", .north: "North"]
        let roundLabel = SKLabelNode(text: "\(windNames[state.roundWind] ?? "") Round")
        roundLabel.fontName = "AvenirNext-Bold"
        roundLabel.fontSize = 15
        roundLabel.fontColor = SKColor(white: 1, alpha: 0.85)
        roundLabel.position = CGPoint(x: center.x, y: center.y + 14)
        infoLayer.addChild(roundLabel)

        let wallLabel = SKLabelNode(text: "Wall \(state.wall.count)")
        wallLabel.fontName = "AvenirNext-Medium"
        wallLabel.fontSize = 13
        wallLabel.fontColor = SKColor(white: 1, alpha: 0.65)
        wallLabel.position = CGPoint(x: center.x, y: center.y - 6)
        infoLayer.addChild(wallLabel)

        for seat in Seat.allCases {
            let f = frame(for: seat)
            let windLetters: [Seat: String] = [.east: "E", .south: "S", .west: "W", .north: "N"]
            var text = windLetters[seat] ?? ""
            if seat == state.dealer { text += " ●" }
            let badge = SKLabelNode(text: text)
            badge.fontName = "AvenirNext-Bold"
            badge.fontSize = 15
            badge.fontColor = seat == state.turn
                ? SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 1)
                : SKColor(white: 1, alpha: 0.55)
            badge.position = f.badgePosition
            infoLayer.addChild(badge)

            let flowers = state[seat].flowerCount
            if flowers > 0 {
                let flowerBadge = SKLabelNode(text: "花×\(flowers)")
                flowerBadge.fontName = "AvenirNext-Medium"
                flowerBadge.fontSize = 12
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
                let ring = SKShapeNode(circleOfRadius: 15)
                ring.strokeColor = SKColor(red: 1, green: 0.85, blue: 0.3, alpha: 0.9)
                ring.lineWidth = 2.5
                ring.position = CGPoint(x: f.badgePosition.x, y: f.badgePosition.y + 5)
                ring.run(.repeatForever(.sequence([
                    .scale(to: 1.2, duration: 0.5),
                    .scale(to: 1.0, duration: 0.5),
                ])))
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
            let parts = name.split(separator: "_")
            guard parts.count >= 2 else { continue }
            let notation = String(parts[1])
            guard notation.count == 2, notation.first?.isNumber == true else { continue }
            let tile = Tile.tiles(notation)[0]
            onTileTapped?(tile)
            return
        }
    }

    // MARK: - Helpers

    private func moveEased(to point: CGPoint, duration: TimeInterval) -> SKAction {
        let action = SKAction.move(to: point, duration: duration)
        action.timingMode = .easeOut
        return action
    }
}

// The view model talks to the scene through this protocol only.
extension GameScene: BoardRenderer {}
