import XCTest

/// End-to-end smoke test through the real UI: menu → How to Play → a solo
/// game played by tapping tiles and buttons → result sheet → next hand.
/// Saves screenshots to $SCREENSHOT_DIR when set (pass
/// TEST_RUNNER_SCREENSHOT_DIR to xcodebuild) and always attaches them.
///
/// Run: xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj
///      -scheme PinoyMahjongUITests -destination '<simulator>' test
@MainActor
final class GameSmokeUITests: XCTestCase {
    private var app: XCUIApplication!
    private var shotIndex = 0

    override func setUp() async throws {
        continueAfterFailure = true
        // The app is landscape-only; an upright iPad would keep the window's
        // coordinates in portrait and the tile taps below would miss.
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        // Argument-domain defaults: apply to this launch only.
        app.launchArguments += ["-gameSpeed", "fast", "-coachMode", "hints"]
    }

    private func shot(_ name: String) {
        shotIndex += 1
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(String(format: "%02d-%@.png", shotIndex, name))
            try? screenshot.pngRepresentation.write(to: url)
        }
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons[label].firstMatch
    }

    func testMenuRulesAndFullSoloHands() throws {
        app.launch()
        XCTAssertTrue(button("New Game").waitForExistence(timeout: 10))
        shot("menu")

        // How to Play: open, page through two lessons, close.
        button("How to Play").tap()
        XCTAssertTrue(app.staticTexts["The goal"].waitForExistence(timeout: 5))
        shot("how-to-play-goal")
        button("Next: The tiles").tap()
        shot("how-to-play-tiles")
        // The label gains ", read" once a previous run has opened the lesson.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Scoring'")).firstMatch.tap()
        shot("how-to-play-scoring")
        button("Close How to Play").tap()
        XCTAssertTrue(button("New Game").waitForExistence(timeout: 5))

        button("About & Privacy").tap()
        XCTAssertTrue(app.staticTexts["About & Privacy"].firstMatch.waitForExistence(timeout: 5))
        shot("about")
        button("Done").tap()
        XCTAssertTrue(button("New Game").waitForExistence(timeout: 5))

        // With a saved game on the device, New Game asks before replacing it.
        let hadSave = button("Resume").exists
        button("New Game").tap()
        let confirm = app.alerts["Start a new game?"]
        if hadSave {
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.buttons["New Game"].tap()
        }
        XCTAssertTrue(button("Menu").waitForExistence(timeout: 15))
        shot("board-start")

        let window = app.windows.firstMatch
        var handsFinished = 0
        var discards = 0
        var claimsSeen = 0
        var revealedOnce = false
        var shotDiscardTurn = false
        let deadline = Date().addingTimeInterval(420)
        let xs: [CGFloat] = [0.5, 0.42, 0.58, 0.35, 0.65, 0.3, 0.7]

        while Date() < deadline, handsFinished < 2 {
            if button("Next Hand").exists {
                shot("result-\(handsFinished + 1)")
                handsFinished += 1
                if handsFinished < 2 { button("Next Hand").tap() }
                continue
            }
            if button("Win!").exists, button("Win!").isHittable {
                shot("win-available")
                button("Win!").tap()
                continue
            }
            if !revealedOnce, button("Show me").exists, button("Show me").isHittable {
                shot("coach-hint")
                button("Show me").tap()
                revealedOnce = true
                shot("coach-revealed")
                continue
            }
            if button("Pass").exists, button("Pass").isHittable {
                claimsSeen += 1
                if claimsSeen <= 2 { shot("claim-prompt-\(claimsSeen)") }
                // Exercise both paths: take every other claim offered.
                let claim = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pung' OR label BEGINSWITH 'Chow' OR label BEGINSWITH 'Kang'")).firstMatch
                if claimsSeen % 2 == 0, claim.exists, claim.isHittable {
                    claim.tap()
                } else {
                    button("Pass").tap()
                }
                continue
            }
            let discard = button("Discard")
            if discard.exists, discard.isHittable {
                var picked = false
                for x in xs {
                    window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.9)).tap()
                    if discard.isEnabled { picked = true; break }
                }
                if picked {
                    if !shotDiscardTurn { shot("tile-selected"); shotDiscardTurn = true }
                    // Rapid double tap: the input lock must make this ONE discard.
                    discard.tap()
                    if discard.exists, discard.isHittable { discard.tap() }
                    discards += 1
                }
                continue
            }
            _ = button("Discard").waitForExistence(timeout: 0.5)
        }

        shot("end")
        XCTAssertGreaterThanOrEqual(handsFinished, 1, "no hand finished within the time limit (discards: \(discards))")
        XCTAssertGreaterThan(discards, 0)
    }
}
