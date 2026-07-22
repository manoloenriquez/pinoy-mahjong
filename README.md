# Pinoy Mahjong

Offline single-player Filipino (Pinoy) mahjong for iOS 17+: one human vs three heuristic bots, standard 16-tile rules (5 sets + 1 pair, `17 + kangCount` winning hand), save/resume, session scoreboard. Swift 6, SwiftUI chrome over a SpriteKit board.

## Structure

- `MahjongKit/` — SPM package, pure logic, no UI imports
  - `MahjongCore` — rules engine: tiles, seeded RNG, wall, state machine with explicit claim window, pure reducer (`Reducer.apply`), backtracking win detector, ambition detectors, marker scoring. `GameState` is `Codable` + `Sendable` + deterministic (same seed + actions ⇒ identical game).
  - `MahjongAI` — heuristic bots (shanten-style distance-to-win estimator, engine-enumerated legal moves only) + headless `GameRunner`.
- `PinoyMahjong/` — app target (XcodeGen)
  - `ViewModel/GameViewModel` (`@MainActor @Observable`) owns `GameState`, drives the turn loop, persists after every committed action.
  - `Scene/GameScene` — pure SpriteKit renderer; animates state diffs, holds no authoritative state.
  - `Views/` — menu, claim prompt, win sheet, scoreboard chrome.

## Setup

```sh
brew install xcodegen         # once
cd PinoyMahjong && xcodegen generate
```

## Run (canonical dev command)

```sh
open PinoyMahjong/PinoyMahjong.xcodeproj   # build & run the PinoyMahjong scheme (landscape iPhone)
```

or headless build:

```sh
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjong \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

## Validate (canonical validation command)

```sh
cd MahjongKit && swift test   # engine + AI suites, incl. 50 full seeded bot-vs-bot games
```

## Board readability (round 2)

- Every tile carries a playing-card-style corner index (rank + suit glyph: `●` Balls, `|` Sticks, `萬` Characters) rendered as a child node over the face — swappable art keeps the indices. Global off-switch: `GameScene.showsTileIndices`.
- The newest settled discard is outlined gold; transient labels narrate every action ("Marlon pungs 1 Ball"); the Log button opens the hand's discard history (reconstructed through `GameState`, order metadata persisted app-side).
- Sort button cycles the hand between **Suit** order and **Sets** grouping (completed sets → partials → isolated); the preference persists via UserDefaults, display-only.
- All prose uses the shared display names in `PinoyMahjong/App/TileDisplay.swift` — Balls/Sticks/Characters/Flower, singular-aware. Change wording there only.

## Options

- **Difficulty** (menu, locked per game, stored in the save): Easy bots fumble — sometimes playing their second-best discard and missing marginal claims, via a deterministic state-hash so replays stay pure — and claim timidly; Normal is the original tuning; Hard claims break-even melds and sheds terminals aggressively.
- **Speed** (menu + in-game tortoise/hare button, changeable any time): Slow 1.6× / Normal / Fast 0.55× — scales every animation and the bots' think delays together via `effectsLayer.speed`.

## Beginner mode (coach)

Toggle **Coach** on the main menu. A fully offline, deterministic advisor (`MahjongAI.Coach`, built on the same distance-to-win estimator the bots use) recommends your best move with plain-language reasons, rings the suggested tile in teal, marks its pick on claim prompts (🎓), and drops one-time beginner tips. Advice is display-only — it never touches game state — and all wording routes through `CoachPhrases` in `TileDisplay.swift`.

## Zoom & devices

- Pinch to zoom the board (anchored at the pinch), two-finger drag to pan while zoomed, double-tap open felt to snap back. Double-tap on a hand tile stays the select-and-discard gesture.
- The board fills the whole screen on every device; `GameScene.bs` scales tiles, layout offsets, and label fonts with screen size — down on small phones (≈0.96× on a 16e), ≈1× on current iPhones, up to ≈1.4× on an 11″ iPad — bounded by the 17-tile hand row. Oversized hands (kangs) fan with overlapping tiles instead of clipping.
- When a bot's higher-priority claim beats yours, a toast explains it ("Marlon's Pung beat your Chow"); a kang that promotes your exposed pung is labeled "Upgrade to Kang".

## Notes

- All rules live in `MahjongCore` and read from `RuleSet` data; ship preset is `RuleSet.standard` (joker off). The AI and UI never re-derive rules — they ask `Reducer.legalActions`/`legalClaims`.
- Tile art is generated at runtime and keyed by tile identity (`tile_5B` etc.); drop images with those names into the asset catalog to replace it without code changes.
- Save file: `Application Support/PinoyMahjong/session.json`, rewritten after every committed action; delete it to reset.
- Out of scope for v1 (by design): multiplayer, jokers/wilds, siete pares, rules-selection UI, monetization, 13/16-flower ambitions, jai-alái pot, dice-doubles.
