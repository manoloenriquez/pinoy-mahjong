# Pinoy Mahjong Product Requirements Document

| Field | Value |
| --- | --- |
| Product | Pinoy Mahjong |
| Document status | Draft for product review |
| Product scope | Current application baseline |
| Platform | iPhone and iPad, iOS/iPadOS 17 or later |
| Orientation | Landscape only |
| Last updated | 1 September 2026 |
| Owner | TBD |

## 1. Product summary

Pinoy Mahjong is a complete, offline-first Filipino mahjong game for iPhone and iPad. A player can play alone against three computer opponents, learn through an optional coach, or host and join a nearby four-seat table over local Wi-Fi or Bluetooth. Empty multiplayer seats are filled by bots.

The product uses the Filipino 16-tile format: players build five sets and one pair, winning with `17 + kang count` tiles. It emphasizes readable tiles, transparent game events, deterministic rules, short setup time, and the ability to continue an interrupted solo session exactly where it stopped.

### Product promise

Start a credible game of Pinoy Mahjong in seconds, with or without three other people, and always understand what the table is doing.

## 2. Problem and opportunity

People who want to play Filipino mahjong may not always have four players, a physical set, or a confident understanding of every claim and scoring rule. Digital mahjong products also vary widely in terminology and rules, making them difficult to use as a dependable substitute for a familiar table.

Pinoy Mahjong addresses this by providing:

- a self-contained single-player table that works without an account or network;
- a consistent rules engine shared by human players, bots, coaching, and multiplayer;
- beginner guidance that explains decisions without taking control away from the player;
- nearby-device play that retains bots when fewer than four people are available; and
- legible presentation designed around the dense 16-tile hand.

## 3. Goals and non-goals

### Goals

1. Let one person complete repeatable games against three capable bots entirely offline.
2. Implement a clear, deterministic version of Filipino 16-tile mahjong using one shipped ruleset.
3. Make the game approachable for a beginner without slowing down an experienced player.
4. Support casual in-person multiplayer among one to four humans on nearby Apple devices.
5. Preserve solo progress across app termination and make multi-hand scores easy to follow.
6. Keep game logic testable, replayable, and independent of the visual layer.

### Non-goals for the current product

- Internet matchmaking, remote accounts, leaderboards, or cloud synchronization.
- Real-money play, wagering, payouts, or monetization.
- User-selectable house rules or alternate mahjong variants.
- Jokers or wild tiles, siete pares, 13/16-flower ambitions, jai-alai pots, or dice-doubles rules.
- Multiplayer rejoin, host migration, or persistence after the table closes.
- A physically simulated wall break, dead wall, or four-at-a-time deal animation.

## 4. Target users

### The returning player

Knows Pinoy Mahjong and wants a quick, dependable game when a full table is unavailable. Values speed, familiar terminology, and bots that do not make obviously illegal moves.

### The learner

Understands little or none of the game. Needs legal choices to be obvious, unfamiliar actions explained in plain language, and recommendations that build confidence without changing the game on their behalf.

### The nearby group

Has two to four people in the same place and wants to play on personal devices without creating accounts. Expects discovery and joining to be quick, with bots filling any open seats.

## 5. Product principles

1. **One rules truth.** The UI, bots, coach, and multiplayer host must use the same legal-action and scoring logic.
2. **The player stays in control.** Advice can recommend and explain; it never performs an action.
3. **Clarity over simulation.** The product should communicate turns, claims, and outcomes more clearly than a literal physical-table simulation would.
4. **Offline by default.** Solo play, coaching, scoring, and resume must require no account, backend, or Internet connection.
5. **Determinism is a feature.** A seed and the same ordered actions must reproduce the same state.
6. **House-rule choices are explicit.** Where Filipino tables differ, the shipped behavior must be documented rather than implied to be universal.

## 6. Scope and priority

| Capability | Priority | Current product expectation |
| --- | --- | --- |
| Solo play against three bots | P0 | Required |
| Standard 16-tile rules and marker scoring | P0 | Required |
| Save and exact resume for solo games | P0 | Required |
| Readable, animated landscape board | P0 | Required |
| Multi-hand scoreboard | P0 | Required |
| Easy, Normal, and Hard bot settings | P0 | Required |
| Slow, Normal, and Fast game speeds | P1 | Required |
| Optional beginner coach | P1 | Required in solo play |
| Nearby local multiplayer | P1 | Required, with documented limitations |
| Discard history, hand sorting, zoom, sound, and haptics | P1 | Required |
| Internet multiplayer and accounts | P2 | Out of scope |
| Additional rulesets and localization | P2 | Future consideration |

## 7. Primary user journeys

### 7.1 Start a solo game

1. The player opens the app and sees the main menu.
2. The player optionally chooses Coach, Difficulty, and Speed.
3. The player taps **New Game**.
4. The game assigns the first dealer with a seeded dice roll, deals the hand, and places the local player at the bottom of the table.
5. The table advances automatically through bot turns and pauses only when the player must discard, claim, declare a kang, or declare a win.

### 7.2 Resume a solo session

1. If a saved solo session exists, the menu presents **Resume**.
2. The player taps **Resume**.
3. The app restores the exact hand, phase, difficulty, dealer and round information, current scores, and current-hand discard history.
4. Play continues from the next required decision. If the hand had just ended, the result sheet reopens.

### 7.3 Learn with Coach

1. The player enables **Coach** on the menu.
2. During each player decision, the coach recommends a discard, claim, pass, kang, or win when applicable.
3. The recommended tile or claim is visually highlighted and accompanied by a brief reason.
4. One-time contextual tips explain key concepts.
5. The player remains free to choose any legal alternative.

### 7.4 Host a nearby table

1. The host supplies or accepts a display name and taps **Host**.
2. The lobby shows all four seats, joined humans, and bot placeholders.
3. The host selects bot difficulty and may start at any time.
4. Bots fill all empty seats, and every device renders its local human at the bottom.
5. The host validates and commits every action and controls progression to the next hand.

### 7.5 Join a nearby table

1. The player taps **Join** and sees discoverable nearby hosts.
2. The player selects a host, connects, and sees the live roster.
3. The player waits for the host to start.
4. During play, the player can act only for their assigned seat.
5. At hand end, the player sees results and waits for the host to start the next hand.

## 8. Functional requirements

### 8.1 Main menu and preferences

- **FR-MENU-01:** The menu must provide New Game, Resume when available, Host, and Join entry points.
- **FR-MENU-02:** The player must be able to select Easy, Normal, or Hard difficulty before a game.
- **FR-MENU-03:** Difficulty must be locked for the life of a solo session and restored with its save.
- **FR-MENU-04:** The player must be able to select Slow, Normal, or Fast speed before play and cycle speed during play.
- **FR-MENU-05:** The player must be able to enable or disable Coach before starting a solo game.
- **FR-MENU-06:** The player may set a local display name for multiplayer. A blank name must fall back to the device name.
- **FR-MENU-07:** Display preferences, including speed, sort mode, coach setting, difficulty selection, and player name, must persist locally.

### 8.2 Game setup and table flow

- **FR-GAME-01:** A table must always contain exactly four seats.
- **FR-GAME-02:** A solo game must assign one local human and three bots.
- **FR-GAME-03:** A new game must use a seeded shuffle and seeded dealer selection.
- **FR-GAME-04:** The dealer must begin with 17 playable tiles and discard first; other players must begin with 16 playable tiles.
- **FR-GAME-05:** The game must automatically draw for bots, obtain bot actions, animate committed events, and continue until human input or hand completion is required.
- **FR-GAME-06:** The UI must expose only legal actions for the local seat in the current phase.
- **FR-GAME-07:** Illegal or stale actions must be rejected without mutating game state.
- **FR-GAME-08:** A hand must end on a valid declared win or when the wall cannot supply a required tile.
- **FR-GAME-09:** At hand end, the result must show the winner or draw, win type, ambitions, markers earned, and current session scoreboard.
- **FR-GAME-10:** The dealer must retain the deal after winning or after a drawn hand. The deal must pass right when another seat wins.
- **FR-GAME-11:** The round wind must advance East to South to West to North after every four dealer passes.

### 8.3 Shipped rules contract

- **FR-RULE-01:** The standard wall must contain 144 tiles: four copies of ranks 1–9 in Balls, Sticks, and Characters, plus 36 bonus tiles treated uniformly as Flowers.
- **FR-RULE-02:** A Flower must be revealed, counted, removed from the playable hand, and replaced from the wall tail until a suited tile is received.
- **FR-RULE-03:** A winning hand must contain exactly five sets and one pair, using `17 + kang count` total tiles.
- **FR-RULE-04:** Supported sets must be Chow, Pung, and Kang.
- **FR-RULE-05:** Chow may be claimed only by the discarder's next seat in turn order. Pung, Kang, and Win may be claimed by any non-discarding seat when legal.
- **FR-RULE-06:** Discard claims must resolve in this order: Win, Kang/Pung, then Chow. Multiple winning claims must resolve to the closest claimant after the discarder in turn order.
- **FR-RULE-07:** A concealed Kang and an exposed Kang must draw a replacement from the wall tail.
- **FR-RULE-08:** Adding the fourth tile to an exposed Pung must open a rob-the-Kang window. Only a legal Win or Pass may be submitted in that window.
- **FR-RULE-09:** A self-drawn win must be classified as Búnot; a win from another player's discard as Tódas; and a win on a stolen Pung upgrade as Robbed Kang.
- **FR-RULE-10:** The shipped standard marker values must be Búnot 2, Tódas 1, Robbed Kang 1, All Chow 1, All Pung 1, All Up 1, Escalera 1, and No Flower 1. Applicable values stack.
- **FR-RULE-11:** Escalera requires the 1-2-3, 4-5-6, and 7-8-9 Chows in one suit.
- **FR-RULE-12:** A Kang must count as a Pung for All Pung. A concealed Kang must not break All Up.
- **FR-RULE-13:** Jokers must remain disabled in the shipped ruleset.
- **FR-RULE-14:** Replacement tiles must come from the wall tail; the current product does not model a separate dead wall.
- **FR-RULE-15:** When a winning hand can be read as more than one set of five sets + pair, it must be scored with the reading worth the most markers (ties keep the detector's deterministic first reading).
- **FR-RULE-16:** A Kang (concealed, claimed, or upgrade) is legal only while the wall holds at least one tile for its replacement.
- The canonical, player-facing rules are `docs/GAME_RULES.md`; the in-app How to Play mirrors it.

### 8.4 Human interaction and board presentation

- **FR-UX-01:** The board must render the local player's hand at the bottom regardless of assigned multiplayer seat.
- **FR-UX-02:** Opponents' concealed tiles must not be revealed during ordinary play.
- **FR-UX-03:** The player must select a specific hand-tile slot before confirming Discard so duplicate tile identities remain unambiguous.
- **FR-UX-04:** The board must display exposed melds, per-seat discards, Flower counts, the wall count, dealer and round context, and current turn status.
- **FR-UX-05:** Every tile must include a readable corner index. All player-facing terminology must use Balls, Sticks, Characters, and Flower consistently.
- **FR-UX-06:** The newest settled discard must be visually distinguished, and a chronological discard log must be available.
- **FR-UX-07:** The player must be told when a higher-priority claim defeats their submitted claim.
- **FR-UX-08:** A promoted exposed Pung must be labeled as an **Upgrade to Kang** rather than an unexplained second declaration.
- **FR-UX-09:** The player must be able to sort the hand by Suit or Sets without changing authoritative game state.
- **FR-UX-10:** The board must support pinch-to-zoom, two-finger pan while zoomed, and double-tap on open felt to reset the view.
- **FR-UX-11:** The interface must scale from supported landscape iPhones to iPads without clipping the playable hand. Oversized Kang hands may overlap in a controlled fan.
- **FR-UX-12:** Draw, discard, claim, and win events should use distinct animation, sound, and haptic feedback where the device supports them.
- **FR-UX-13:** A claim decision must list only legal claims plus Pass and must wait for the human response; there is no claim timer in the current product.

### 8.5 Bots and difficulty

- **FR-AI-01:** Bots must choose only from actions enumerated as legal by the shared rules engine.
- **FR-AI-02:** Bot decisions must be pure and deterministic for the same game state, seat, rules, difficulty, and action history.
- **FR-AI-03:** Normal difficulty must use the baseline heuristic strategy with an occasional deterministic second-best discard (skill 0.8) plus tile efficiency over visible information (discards and exposed melds only). *(Revised 1 October 2026, launch review.)*
- **FR-AI-04:** Easy difficulty must sometimes choose a second-best discard or miss a marginal claim through a deterministic, replay-safe mechanism.
- **FR-AI-05:** Hard difficulty must use more aggressive claim behavior and terminal-tile shedding than Normal, and must defend (discard safer tiles) when an opponent shows three or more exposed sets. No difficulty may read concealed hands, other seats' concealed kangs, or the wall.
- **FR-AI-06:** A complete all-bot hand must always terminate in a win or exhausted-wall draw without an illegal transition or deadlock.

### 8.6 Beginner coach

- **FR-COACH-01:** Coach must operate entirely offline and use the same legal actions and distance-to-win analysis available to bots.
- **FR-COACH-02:** Coach must recommend one legal move for each local-player discard or claim decision when advice is available.
- **FR-COACH-03:** Coach must provide a short, plain-language reason and visually mark the recommendation. Coach has three levels: Off, Hints (principle first, the pick revealed on "Show me"), and Full. When a discard leaves the hand one tile from winning, Coach names the winning tiles.
- **FR-COACH-04:** Coach output must be presentation-only and must never mutate game state or submit a move.
- **FR-COACH-05:** Beginner tips must be contextual and shown once per concept unless local preferences are reset.
- **FR-COACH-06:** Coach must be disabled in multiplayer for the current release.

### 8.7 Solo persistence and session scoring

- **FR-SAVE-01:** A solo session must be saved atomically after every committed action.
- **FR-SAVE-02:** The save must include authoritative game state, session markers, hands played, dealer-pass count, current-hand discard ordering, and locked difficulty.
- **FR-SAVE-03:** Resume must reconstruct the same legal state and next actor without replaying cosmetic animations from the beginning of the hand.
- **FR-SAVE-04:** Starting a new solo game must replace the prior solo session after the player chooses New Game.
- **FR-SCORE-01:** Markers earned by each seat must accumulate across hands until the player ends the game.
- **FR-SCORE-02:** The running marker tally must remain visible during play and on the result sheet.
- **FR-SCORE-03:** Scoring must use markers only. The stored currency-per-marker setting must not produce a payout UI in the current product.

### 8.8 Nearby multiplayer

- **FR-MP-01:** Multiplayer must use local peer discovery over nearby Wi-Fi or Bluetooth and require no account.
- **FR-MP-02:** A host lobby must show all four seats, connected humans, and bot placeholders.
- **FR-MP-03:** The host must be able to start with one to four humans; bots fill all empty seats at the host's chosen difficulty.
- **FR-MP-04:** The host must own the canonical game state, validate all proposed actions through the shared reducer, and broadcast ordered committed actions.
- **FR-MP-05:** Each peer must replay committed actions using the shared seed and rules.
- **FR-MP-06:** Each commit must include sequence and state-integrity data sufficient to detect a gap or divergence. A peer must request and apply a full-state resynchronization when needed.
- **FR-MP-07:** A peer must be able to propose actions only for its assigned human seat.
- **FR-MP-08:** If a non-host player disconnects, their seat must convert to a bot and all remaining devices must receive a notice.
- **FR-MP-09:** If the host leaves or becomes unavailable, peers must be informed that the game ended and returned safely to the menu.
- **FR-MP-10:** The host must confirm before ending an active table for everyone.
- **FR-MP-11:** Only the host may start the next hand; peers must wait for the host's command.
- **FR-MP-12:** Multiplayer sessions must not be presented as resumable in the current release. Backgrounding is treated as a disconnect.

## 9. Information architecture and key surfaces

| Surface | Primary purpose | Required content/actions |
| --- | --- | --- |
| Main Menu | Choose mode and preferences | Resume, New Game, player name, Host, Join, Coach, Difficulty, Speed |
| Host Lobby | Assemble a nearby table | Four-seat roster, bot placeholders, Difficulty, Start, Back |
| Join Lobby | Find and enter a table | Host discovery, connection status, roster, waiting state, Back |
| Game Board | Play a hand | Hand, opponents, melds, rivers, wall, Flowers, turn status, scores, legal actions |
| Claim Prompt | Resolve a human claim decision | Source tile/player, legal claims, Pass, optional coach reason |
| Discard Log | Review settled discards | Chronological entries grouped for readability, latest first |
| Result Sheet | Understand outcome and continue | Winner/draw, win type, ambitions, markers, session scores, Next Hand/Menu |

## 10. Non-functional requirements

### Correctness and determinism

- **NFR-01:** The same seed and ordered action sequence must produce bit-equivalent logical states and checksums on every participating device.
- **NFR-02:** Rules, AI, and network message logic must remain independent of SwiftUI, UIKit, and SpriteKit.
- **NFR-03:** Authoritative state must change only through validated reducer actions.
- **NFR-04:** At least 50 seeded, full bot-versus-bot simulations must pass in automated validation without a deadlock, illegal action, or nondeterministic result.

### Reliability and data integrity

- **NFR-05:** Terminating the app after any committed solo action must lose no earlier committed action.
- **NFR-06:** A malformed or incompatible local save must fail safely to the menu rather than crash.
- **NFR-07:** Multiplayer sequence gaps and checksum mismatches must trigger recovery rather than silent divergence.

### Performance and responsiveness

- **NFR-08:** Player input must receive immediate visual acknowledgement, even when advice or bot analysis runs in the background.
- **NFR-09:** Rendering and animation should target the native 60 Hz refresh cadence on supported devices under ordinary board load.
- **NFR-10:** Coach analysis and bot thinking must not block the main UI actor.

### Compatibility and maintainability

- **NFR-11:** The app must build with Swift 6 strict concurrency for iOS 17 or later.
- **NFR-12:** The app must support landscape-left and landscape-right on iPhone and iPad.
- **NFR-13:** Rules values must be stored in the ruleset rather than hard-coded across the engine, bots, or UI.
- **NFR-14:** Player-facing tile and action vocabulary must come from one presentation layer so terminology cannot drift between surfaces.

### Accessibility

- **NFR-15:** Interactive controls must expose meaningful accessibility labels, values, and disabled states.
- **NFR-16:** Legal actions, selection, turn state, and coach recommendations must not be communicated by color alone.
- **NFR-17:** Text must remain readable without clipping on all supported landscape device sizes.
- **NFR-18:** Full VoiceOver play of the SpriteKit board is a release-readiness question to validate; any gap must be documented before App Store submission.

### Privacy and security

- **NFR-19:** Solo play must send no gameplay or personal data to a backend.
- **NFR-20:** Player name and gameplay saves must remain local to the device, except that the chosen display name and game messages are shared with participants in a nearby multiplayer session.
- **NFR-21:** The app must request local-network access only when needed for Host or Join and explain why it is required.
- **NFR-22:** Full-state multiplayer replication, including the possibility that a modified client could inspect concealed hands, is an accepted current limitation and must not be described as cheat-resistant.

## 11. Success measures

Because the product is offline-first and has no analytics backend, product outcomes should initially be measured through automated validation, TestFlight feedback, and structured usability sessions. Analytics must not be added without a separate privacy decision.

### Release quality measures

- 100% pass rate for rules, AI, network-protocol, and app unit tests on the release candidate.
- 50 consecutive seeded bot simulations complete without illegal state, deadlock, or nondeterministic replay.
- Save/resume verification succeeds from every game phase, including open discard claims, a rob-the-Kang window, and a completed hand.
- Two to four physical devices can complete a multiplayer hand, including a peer disconnect and automatic bot takeover.
- No critical or high-severity crash, state-corruption, or concealed-hand disclosure defect remains open at release.

### Product outcome hypotheses

- At least 80% of first-time test participants can begin a solo game and complete their first required action without external instruction.
- With Coach enabled, at least 80% of beginner test participants can explain why the recommended move is legal after one hand.
- At least 90% of nearby-group test sessions can discover, join, and start a table in under two minutes on the first attempt.
- Returning solo testers consistently report that Resume returns them to the decision they expected.

These targets are hypotheses until a baseline usability study is run.

## 12. Acceptance criteria for release

The current product baseline is acceptable when all of the following are true:

1. A solo player can start, play, finish, score, continue to another hand, quit, and resume without a rules error or lost committed action.
2. Every action exposed by the UI or selected by a bot is present in the rules engine's legal action set.
3. All supported winning shapes, claims, claim priorities, Kangs, Flower replacement, win types, ambitions, and marker totals have automated coverage.
4. Easy, Normal, and Hard produce distinct intended behavior while remaining deterministic.
5. Coach recommendations are always legal, never mutate state, and do not cover the controls they describe.
6. The board remains playable on the smallest supported landscape iPhone and a supported iPad.
7. A host and at least one peer can complete a full hand with identical state checksums after every commit.
8. A peer disconnect converts that seat to a bot; a host disconnect ends the table cleanly.
9. The app builds successfully from the generated Xcode project under Swift 6 strict concurrency.
10. The complete package test suite and app test suite pass on the release candidate.

## 13. Risks and mitigations

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Filipino house rules vary | Players may dispute behavior or scoring | Publish the exact shipped rules, keep values data-driven, and validate choices with representative players |
| A 16-tile hand is dense on phones | Mis-taps and clipped controls | Landscape-only layout, scaling, controlled tile overlap, zoom/pan, and slot-based selection |
| Beginners cannot interpret claims | Early abandonment | Legal-only prompts, Coach reasons, one-time tips, action narration, and claim-loss notices |
| Bot changes break replay determinism | Corrupt saves or multiplayer divergence | Pure decisions, seeded/state-derived variation, simulation tests, and state checksums |
| Host-authoritative local play is fragile when the host leaves | Table cannot continue | Clear host ownership, destructive-action confirmation, and an explicit clean end state for peers |
| Full-state replication enables cheating on modified clients | Unfair multiplayer play | Treat nearby multiplayer as trusted-table play and document the limitation; consider redacted state later |
| Rules and presentation terminology drift | Confusing or contradictory UI | One engine entry point for rules and one shared presentation vocabulary |

## 14. Open product decisions

1. **Canonical house-rule validation:** Who is the final rules authority for dealer retention on a draw, round-wind rotation, opening-hand Búnot, All Up treatment of concealed Kangs, and the +1 ambition values?
2. **Release framing:** Should nearby multiplayer ship in the same marketed release as the solo product, or be presented as a later 1.x feature?
3. **Session endpoint:** Is a game intentionally open-ended across hands, or should there be a target score, fixed number of rounds, or explicit final standings?
4. **Accessibility bar:** Is complete VoiceOver gameplay a launch requirement, or a named follow-up with a documented limitation?
5. **Language:** Is English-only presentation sufficient, or should Filipino/Tagalog localization be included?
6. **Settings:** Should sound and haptics receive independent on/off controls?
7. **New Game overwrite:** Should New Game require confirmation when a resumable solo session exists?
8. **Rules education:** ~~Does the app need a standalone How to Play/rules reference in addition to Coach?~~ Resolved 1 October 2026: How to Play ships (menu and in-game), mirroring `docs/GAME_RULES.md`.
9. **Multiplayer privacy:** Should a later protocol send each peer a redacted view instead of the full canonical state?
10. **Instrumentation:** Are privacy-preserving, opt-in diagnostics needed, or should all outcome measurement remain external to the app?

### Decisions taken (9 September 2026)

Recorded after the code audit against this document. Each is the shipped behavior; revisit only with a deliberate product change.

| Topic | Decision |
| --- | --- |
| Concealed kang display | Rendered as four tile backs to every other seat, with no tint. Only the owner sees the faces, tinted darker. Strictest reading of FR-UX-02. |
| Backgrounding in multiplayer (FR-MP-12) | Hard disconnect on `.background`: a peer leaves (seat becomes a bot), a host ends the table ("The host left the table."). `.inactive` is ignored. No grace period; rejoin remains a non-goal. |
| Dealer retention and round wind (FR-GAME-10/11) | Policy moved into the engine (`MahjongCore.HandRotation`) and unit-tested. Dealer keeps the deal on a win or a draw; passes right otherwise; wind advances every four passes and wraps after sixteen. |
| Session endpoint (open decision 3) | Remains open-ended; the wrapping round wind is documented in the README. |
| Accessibility bar (open decision 4) | A VoiceOver overlay for the board ships now (hand navigation, table and opponent summaries). Rivers and melds are summarized, not individually navigable; documented in the README as the remaining gap. |
| New Game overwrite (open decision 7) | Unchanged: no confirmation. The Resume button stays primary while a save exists. |
| Save format | `SessionState` carries a version; unreadable or newer-format files are deleted rather than offered as Resume (NFR-06). |
| Host End Game (FR-MP-10) | Both the in-game Menu button and the result sheet's End Game confirm before ending the table. |

## 15. Future considerations

Future work should be prioritized only after rules validation, accessibility review, and real-device usability testing. Candidate directions include:

- multiplayer rejoin and host migration;
- concealed-hand-safe network replication;
- additional validated Filipino house-rule presets;
- localization;
- optional online private tables;
- stronger or more varied bot personalities; and
- session summaries and lifetime statistics stored locally.

## 16. Technical delivery constraints

These constraints protect the product requirements and are not implementation preferences:

- `MahjongCore` is the sole authority for rules and state transitions.
- `MahjongAI` consumes game state and engine-enumerated legal moves; it must not reimplement rules.
- `GameViewModel` owns app state and changes it only through the reducer.
- `GameScene` is a stateless renderer and the only layer that may operate on SpriteKit nodes and actions.
- The engine and bots use Foundation value types that are `Codable` and `Sendable`.
- The generated Xcode project is derived from `PinoyMahjong/project.yml`; durable project configuration belongs in that file.

### Required validation commands

```sh
cd MahjongKit && swift test
```

```sh
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj \
  -scheme PinoyMahjong \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```
