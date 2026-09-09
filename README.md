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

## Local multiplayer

- **Host** / **Join** on the main menu play over MultipeerConnectivity (same Wi-Fi/Bluetooth, no accounts). 1–4 humans; the host taps Start whenever — **bots fill every empty seat** at the host's difficulty. Each device renders its own seat at the bottom.
- Architecture: authoritative host + deterministic action replication. The host owns the canonical `GameState`, runs the bots, and vets every move through the `Reducer`; peers send `propose(action)` for their own seat and every device replays the host's `commit`s through its local engine — the shared seed makes states bit-identical, so only Actions travel. Each commit carries a state checksum; a mismatch or gap triggers an automatic full-state resync.
- Wire protocol lives in the UI/network-free `MahjongNet` package target (`NetMessage`/`MessageCodec`/`CommitLog`); the MC session + lobby live in `PinoyMahjong/Multiplayer/`. `LoopbackTransport` runs a host+peer pair in-process — `PinoyMahjongTests` plays full networked hands with it.
- Disconnects: a dropped player's seat converts to a bot mid-hand (banner on every device); if the host leaves, peers get an alert and return to the menu.
- v1 limitations (by design): full-state replication (a debugged device could peek at hands), no rejoin/host migration, backgrounding = disconnect, multiplayer sessions aren't saved/resumable, coach disabled.

## Accessibility

- The SpriteKit board is pixels only, so `Views/BoardAccessibilityOverlay.swift` publishes it to VoiceOver as a few elements: a **Table** summary (round wind, dealer, wall count, whose turn), one element per **opponent** (exposed sets, flowers, last discard), and an adjustable **Your hand** element — swipe up/down to move the selection tile by tile, double-tap to discard, with **Win** / **Kang** as custom actions when legal. Claim prompts, the result sheet, menu, and lobby are ordinary SwiftUI controls with labels, values, and selected traits.
- Known limits: rivers and melds are summarised per seat, not individually navigable (the Log panel lists every discard as plain text); animations carry no VoiceOver announcements beyond the state change. Full VoiceOver play is therefore possible but slower than sighted play — documented per PRD NFR-18.
- Nothing is conveyed by colour alone: selection lifts the tile, turn state has a text chip, coach picks carry an icon and text, selected menu segments carry a checkmark, the Log chip switches icon when open.

## Known limitations (by design, see PRD.md)

- **Backgrounding ends multiplayer.** Swiping home leaves the table: a peer's seat converts to a bot, a host's exit ends the game for everyone. Control Center / notification pulls (`.inactive`) do not. No rejoin, no host migration.
- **Sessions are open-ended.** The round wind wraps North → East after sixteen deal passes; there is no target score or final standings screen.
- **Full-state replication.** Peers receive the whole `GameState` on resync, so a modified client could inspect concealed hands. Nearby play is trusted-table play.
- **Saves are versioned.** `SessionState.currentVersion` is bumped when the format changes; an unreadable or newer-format file is deleted rather than offered as Resume.
- **Physical-device multiplayer** needs the manual pass in `docs/device-test-checklist.md` — CI proves the protocol in-process only.

## Notes

- All rules live in `MahjongCore` and read from `RuleSet` data; ship preset is `RuleSet.standard` (joker off). The AI and UI never re-derive rules — they ask `Reducer.legalActions`/`legalClaims`.
- Tile art is generated at runtime and keyed by tile identity (`tile_5B` etc.); drop images with those names into the asset catalog to replace it without code changes.
- Save file: `Application Support/PinoyMahjong/session.json`, rewritten after every committed action (solo games only); delete it to reset.
- Out of scope for v1 (by design): jokers/wilds, siete pares, rules-selection UI, monetization, 13/16-flower ambitions, jai-alái pot, dice-doubles. Multiplayer shipped post-v1 as local-network only (no internet play).
