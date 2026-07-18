# Pinoy Mahjong — Agent Guide

## Purpose
Complete offline single-player Filipino mahjong game for iOS (human vs 3 bots). v1 feature-complete: engine, AI, animated board, save/resume, scoreboard.

## Stack
Swift 6 (strict concurrency), SwiftUI + SpriteKit app over two SPM library targets (`MahjongCore`, `MahjongAI`). Swift Testing (not XCTest). XcodeGen generates the app project. iOS 17+, landscape only.

## Structure
- `MahjongKit/Sources/MahjongCore` — the ONLY place rules live. Pure Foundation, value types, `Codable`/`Sendable`, seeded RNG inside `GameState`. All transitions via `Reducer.apply(_:to:rules:)`.
- `MahjongKit/Sources/MahjongAI` — bots; pure functions of `(GameState, seat, RuleSet)`; must enumerate moves via `Reducer.legalActions`/`legalClaims`, never re-implement rules.
- `PinoyMahjong/` — app. `GameViewModel` owns state (never mutates except via `apply`); `GameScene` is a stateless renderer; only `GameScene` touches `SKNode`/`SKAction`.
- Presentation vocabulary (Balls/Sticks/Characters/Flower) lives ONLY in `PinoyMahjong/App/TileDisplay.swift` — every text surface routes through it. Hand sort modes in `ViewModel/HandSort.swift` are display-only (UserDefaults pref, never in GameState). Discard-log ordering refs persist in `SessionState.discardLog` (app-side; global order is not derivable from GameState — see comments).

## Commands
- Validate: `cd MahjongKit && swift test` (must stay green; includes 50-game deterministic bot simulation).
- Regenerate project after adding/removing app files: `cd PinoyMahjong && xcodegen generate`.
- Build: `xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjong -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build`.

## Cautions
- Determinism is load-bearing: same seed + same action sequence must replay identically (save/resume depends on it). Don't introduce unseeded randomness into the engine or bots; app-level cosmetic randomness only.
- Keep engine/AI free of UIKit/SwiftUI/SpriteKit imports.
- `RuleSet.standard` is the only shipped ruleset; rule values belong in `RuleSet` data, not engine code. Joker support is a guarded extension point (`jokerEnabled` must stay false in v1).
- The winning shape is exactly 5 sets + 1 pair with `17 + kangCount` tiles — see the invariant comments in `WinDetection.swift` before touching hand-size logic.
- Env: none (fully offline, no secrets, no backend).
