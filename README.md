# Pinoy Mahjong

Offline Filipino (Pinoy) mahjong for iOS 17+: play three bots solo or friends nearby (MultipeerConnectivity, no internet), standard 16-tile rules (5 sets + 1 pair, `17 + kangCount` winning hand), save/resume, session scoreboard, an in-app How to Play course and an optional coach. Swift 6, SwiftUI chrome over a SpriteKit board.

- **Rules:** `docs/GAME_RULES.md` is the canonical rules reference (and lists the house-rule choices that need owner confirmation).
- **Launch status:** `docs/LAUNCH_READINESS.md` (audit, fixes, backlog); `docs/testflight-release.md` (shipping); `docs/device-test-checklist.md` (physical multiplayer pass).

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
  -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO
```

App tests and the UI smoke test need a concrete simulator; simulator names
change between Xcode releases, so list them with `xcrun simctl list devices
available` and pass `-destination 'platform=iOS Simulator,id=<UDID>'`.

```sh
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjong -destination 'platform=iOS Simulator,id=<UDID>' test CODE_SIGNING_ALLOWED=NO
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjongUITests -destination 'platform=iOS Simulator,id=<UDID>' test CODE_SIGNING_ALLOWED=NO
```

The UI smoke test plays two solo hands through the real interface (menu,
How to Play, coach hints, claims, a rapid double-tap discard, result sheet);
set `TEST_RUNNER_SCREENSHOT_DIR=/some/dir` to keep its screenshots.

## Validate (canonical validation command)

```sh
cd MahjongKit && swift test   # engine + AI suites, incl. 50 full seeded bot-vs-bot games
```

Long AI soak (opt-in, release build; plays N hands per difficulty plus mixed tables):

```sh
cd MahjongKit && MAHJONG_LONG_SIM=1000 swift test -c release --filter longSimulation
```

## Board readability (round 2)

- Every tile carries a playing-card-style corner index (rank + suit glyph: `●` Balls, `|` Sticks, `萬` Characters) rendered as a child node over the face — swappable art keeps the indices. Global off-switch: `GameScene.showsTileIndices`.
- The newest settled discard is outlined gold; transient labels narrate every action ("Marlon pungs 1 Ball"); the Log button opens the hand's discard history (reconstructed through `GameState`, order metadata persisted app-side).
- Sort button cycles the hand between **Suit** order and **Sets** grouping (completed sets → partials → isolated); the preference persists via UserDefaults, display-only.
- All prose uses the shared display names in `PinoyMahjong/App/TileDisplay.swift` — Balls/Sticks/Characters/Flower, singular-aware. Change wording there only.

## Options

- **Difficulty** (menu, locked per game, stored in the save): Easy bots fumble — sometimes playing their second-best discard and missing marginal claims, via a deterministic state-hash so replays stay pure — and claim timidly; Normal plays like a competent casual player (an occasional second-best discard) with tile efficiency (keeps the shape that accepts the most *unseen* tiles, counted from discards and exposed melds via `MahjongAI.VisibleTiles`); Hard never fumbles and adds break-even claims, terminal shedding and cost-free defense (among equally good discards, the one least likely to complete a threatening opponent's hand). Measured over 400-hand mixed tables: Hard beats Normal ~60:40, Normal beats Easy ~73:27. No level reads hidden hands, other seats' concealed kangs, or the wall — `DifficultyTests` scrambles that hidden data and proves decisions don't change. `Difficulty.makeBot()` is the single place bots are built.
- **Speed** (menu + in-game tortoise/hare button, changeable any time): Slow 1.6× / Normal / Fast 0.55× — scales every animation and the bots' think delays together via `effectsLayer.speed`.

## Beginner mode (coach)

Choose **Coach: Off / Hints / Full** on the main menu or the in-game **?** menu. A fully offline, deterministic advisor (`MahjongAI.Coach`, built on the same distance-to-win estimator and visible-tile efficiency the bots use) explains the principle behind the right move; **Hints** stops there until you tap **Show me**, **Full** names the move outright, rings the suggested tile in teal and marks its pick on claim prompts (🎓). When a discard leaves you one tile from winning it names the winning tiles and how many are unseen. One-time beginner tips appear in context. **How to Play** (menu and in-game) is a ten-lesson illustrated course plus a glossary; the result sheet shows the winning hand as five sets and a pair with each scoring item explained. Advice is display-only — it never touches game state — and all wording routes through `CoachPhrases` in `TileDisplay.swift`.

## Zoom & devices

- Pinch to zoom the board (anchored at the pinch), two-finger drag to pan while zoomed, double-tap open felt to snap back. Double-tap on a hand tile stays the select-and-discard gesture.
- The board fills the whole screen on every device. `Scene/BoardLayout.swift` is the only place that positions hands, exposed sets, rivers, names and the Discard/Win row (the scene and the SwiftUI controls both read it), and `BoardLayoutTests` checks that nothing overlaps from an iPhone SE to a 13″ iPad. It must be given the full view size, not the safe area. Its `scale` sizes tiles, layout offsets, and label fonts with the screen — down on small phones (≈0.96× on a 16e), ≈1× on current iPhones, up to ≈1.4× on an 11″ iPad — bounded by the 17-tile hand row. Oversized hands (kangs) fan with overlapping tiles instead of clipping.
- When a bot's higher-priority claim beats yours, a toast explains it ("Marlon's Pung beat your Chow"); a kang that promotes your exposed pung is labeled "Upgrade to Kang".

## Local multiplayer

- **Host** / **Join** on the main menu play over MultipeerConnectivity (same Wi-Fi/Bluetooth, no accounts). 1–4 humans; the host taps Start whenever — **bots fill every empty seat** at the host's difficulty. Each device renders its own seat at the bottom.
- Architecture: authoritative host + deterministic action replication. The host owns the canonical `GameState`, runs the bots, and vets every move through the `Reducer`; peers send `propose(action)` for their own seat and every device replays the host's `commit`s through its local engine — the shared seed makes states bit-identical, so only Actions travel. Each commit carries a state checksum; a mismatch or gap triggers an automatic full-state resync. Every 4 s the host repeats its last step (and `.start` to a peer it hasn't heard from), so one lost message can't freeze the table.
- Wire protocol lives in the UI/network-free `MahjongNet` package target (`NetMessage`/`MessageCodec`/`CommitLog`); the MC session + lobby live in `PinoyMahjong/Multiplayer/`. `LoopbackTransport` runs a host+peer pair in-process — `PinoyMahjongTests` plays full networked hands with it.
- Disconnects: a dropped player's seat converts to a bot mid-hand (banner on every device); if the host leaves, peers get an alert naming the table and return to the menu. If Local Network access is off, Host/Join say so and offer **Open Settings**; a join the host never answers gives up after 25 s. The wire protocol is version 3 (October 2026 rule fixes); mismatched builds are refused with an "update both devices" message.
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
- Save file: `Application Support/PinoyMahjong/session.json`, rewritten after every committed action (solo games only); delete it to reset. A save that was already sitting on a finished hand when 1.0 (2) installed reopens its result sheet with the score it was given at the time (markers were already booked); every new hand uses best-reading scoring.
- Privacy: `PinoyMahjong/App/PrivacyInfo.xcprivacy` declares no tracking, no collected data, and UserDefaults (reason CA92.1). App Store privacy label: Data Not Collected. The policy is in the app under **About & Privacy** (`Views/AboutView.swift`) and in `docs/privacy-policy.md`; change both together.
- App Store listing drafts (description, keywords, categories, age rating, review notes) are in `metadata/`, in the layout the `asc metadata` commands read.
- Out of scope for v1 (by design): jokers/wilds, siete pares, rules-selection UI, monetization, 13/16-flower ambitions, jai-alái pot, dice-doubles. Multiplayer shipped post-v1 as local-network only (no internet play).
