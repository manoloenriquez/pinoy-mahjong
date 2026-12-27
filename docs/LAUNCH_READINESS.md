# Pinoy Mahjong — Launch Readiness Review

## Second review: 27 December 2026 (after build 5, for the App Store release)

Full pass over rules, view model, multiplayer, scene and views, plus crafted
late-game boards in the simulator and two independent code reviews. The rules
engine held up: no legality or scoring change, so the wire protocol stays at 3.

| Priority | Finding | Status |
| --- | --- | --- |
| P0 | The board was laid out for the safe area but drawn over the whole screen, so every tile was stretched and names, winds, flower counts and exposed sets covered each other late in a hand. | Fixed: `BoardLayout`, tested at eight screen sizes |
| P0 | Scores of the other players were cut off in the toolbar. | Fixed |
| P0 | "Wall exhausted" stayed on the next hand's board after a draw. | Fixed |
| P0 | Nearby play: if the last message before a player's turn was lost, the table froze for good. | Fixed: the host repeats its last step |
| P0 | A long emoji name crashed Host/Join (MultipeerConnectivity's 63-byte limit). | Fixed |
| P1 | A delayed move could answer a later claim window. | Fixed: moves carry the live sequence number |
| P1 | When the host closed the table from the result sheet, peers waited for the next hand forever. | Fixed |
| P1 | A damaged save could crash on Resume. | Fixed: refused and cleared |
| P1 | An abandoned move's animation could act on the next game. | Fixed |
| P1 | The screen could lock mid-game in nearby play, which leaves the table. | Fixed |
| P1 | New Game replaced a saved game without asking. | Fixed |
| P1 | VoiceOver read every loose label on the board ("花×6", "N") besides the proper descriptions. The claim buttons could also be unreachable in the UI test on iPad; that has not recurred. | Fixed: the raw SpriteKit view is hidden from accessibility |
| P2 | Coach promised winning tiles that were all already visible. | Fixed |
| P2 | Corner index printed over the tile art; face-down tiles nearly invisible; concealed kangs shown face-up while animating. | Fixed |
| P2 | No privacy policy in the app, no store listing. | Added (About & Privacy, `metadata/`, `docs/support.md`) |

A two-simulator nearby game on 27 December (a full hand, the next deal, the host
vanishing, then a joiner vanishing) gave both devices the same result and
recovered from both exits. It also showed three display bugs, all fixed: the
"Waiting for…" chip shortened every name in the score bar to "…", the turn ring
crossed opponents' names, and the table flashed grey as it opened.

Winning after choosing Pung or Chow on the winning tile is intended and now
documented in `GAME_RULES.md` §5.

**Still needs a person:** nearby play on real devices and VoiceOver on a real
device (`device-test-checklist.md`), and the App Store Connect steps in
`testflight-release.md`. The house rules were settled on 27 December; see
`GAME_RULES.md` "House rules".

---

## First review

Review date: 1 October 2026. Ships as 1.0 (build 2). Baseline: `main` at `17c2644`, tagged
`pre-launch-review-2026-10-01` before any change.

## Executive summary

The engine is in good shape: a pure, deterministic, well-tested reducer with an
explicit claim window, a host-authoritative multiplayer protocol with sequenced
commits, checksums and resync, and an offline-only app with no network calls.

The review found four launch blockers and a cluster of beginner-experience
gaps that matter for the product promise ("a complete beginner can learn").

| # | Priority | Finding | Status |
| --- | --- | --- | --- |
| 1 | P0 | No privacy manifest; the app reads/writes `UserDefaults` (a required-reason API). App Store Connect rejects uploads missing the declaration. | Fixed |
| 2 | P0 | The generated `Info.plist` hardcodes `CFBundleVersion 1` / `1.0`, so bumping `CURRENT_PROJECT_VERSION` never changes the uploaded build — every upload after the first would be refused as a duplicate. | Fixed |
| 3 | P0 | Scoring used the first decomposition the win search found (triples before runs), not the best one. A hand that qualifies for All Chow (e.g. 1-1-1 2-2-2 3-3-3 read as three 1-2-3 runs) was scored without it. | Fixed |
| 4 | P0 | Kang was offered with an empty wall. Declaring it banked the set and then silently ended the hand as a draw (no replacement tile exists). | Fixed |
| 5 | P1 | No rules reference or how-to-play anywhere in the app; the coach only recommends moves. | Fixed |
| 6 | P1 | The result sheet never shows the winning hand. An opponent's hand stays face-down, so the player cannot see why it won. | Fixed |
| 7 | P1 | Difficulty levels differ only in claim appetite and a fumble rate; no level uses visible information (discards, melds) and none defends. | Fixed |
| 8 | P1 | Coach always names the exact tile — it reveals moves rather than teaching principles. No "you're waiting on…" information. | Fixed |
| 9 | P1 | A denied Local Network permission (or any advertise/browse start failure) fails silently: "Looking for nearby tables…" spins forever. | Fixed |
| 10 | P1 | A join attempt that MultipeerConnectivity never resolves leaves "Connecting…" up indefinitely. | Fixed |
| 11 | P1 | Rapid double taps can replace the first discard with the second before the first commits (the commit task had not started yet). | Fixed |
| 12 | P2 | Sound stops permanently after an audio interruption (phone call); the engine is never restarted. | Fixed |
| 13 | P2 | No Reduce Motion handling on the board (sparkles, pulses, coach ring pulse). | Fixed |
| 14 | P2 | Menu name field capsule is stretched by its vertical divider; subtitle says "you vs three bots" although multiplayer exists. | Fixed |
| 15 | P2 | Documented build command (`name=iPhone 17 Pro`) no longer resolves on Xcode 27. | Fixed |
| 16 | P2 | Multiplayer copy uses "host disconnected" without naming the table; lobby text says "same Wi-Fi" though Bluetooth/peer-to-peer Wi-Fi also work. | Fixed |
| 17 | P3 | Rejoin after disconnect, host migration, redacted-state replication, rematch lobby, lifetime statistics, custom rules UI. | Backlog |

## Current product state

- **Architecture.** `MahjongKit` SPM package (`MahjongCore` rules, `MahjongAI`
  bots/coach, `MahjongNet` wire protocol) under a SwiftUI + SpriteKit app.
  `GameViewModel` (`@MainActor @Observable`) is the single owner of state and
  mutates only through `Reducer.apply`. `GameScene` is a stateless renderer.
- **Concurrency.** Swift 6 strict concurrency, complete checking. Bot and coach
  decisions run in detached tasks over `Sendable` value types.
- **Persistence.** Solo session saved atomically after every committed action
  (`Application Support/PinoyMahjong/session.json`, versioned). Preferences in
  `UserDefaults`. Multiplayer is never saved.
- **Multiplayer.** MultipeerConnectivity, encryption required. Host is
  authoritative; peers propose, the host vets through the reducer and
  broadcasts sequenced commits with a SHA-256 state checksum; gaps or
  mismatches trigger a full snapshot resync. Disconnected peers become bots.
- **AI.** Shanten-style distance-to-win estimator plus heuristic tie-breaks.
- **Coach.** Pure function over the same estimator and engine legal moves.
- **Platform.** iOS 17+, iPhone and iPad, landscape only, no network, no
  accounts, no analytics, no third-party dependencies.
- **Tests (baseline).** 71 package tests, 23 app tests, CI on GitHub Actions.

## Rules audit

The canonical rules now live in `docs/GAME_RULES.md`. The implementation is a
consistent, common Philippine variant: 144 tiles where all 36 non-suit tiles
(winds, dragons, flowers, seasons) are uniform Flowers; 16-tile hands; dealer
holds 17 and discards first; 5 sets + 1 pair to win.

Traced and verified in code and tests: wall composition and seeded shuffle;
dealing and dealt-flower replacement; turn order; draw/flower settlement;
discard; claim window with Win > Pung/Kang > Chow priority and nearest-seat
tie-break; Chow only by the discarder's successor; concealed, claimed and
promoted Kang with tail replacement; rob-the-kang window; búnot/tódas/robbed
kang classification; marker table; exhausted wall; dealer retention and wind
rotation.

Defects found and fixed: items 3 and 4 above.

House-rule choices are listed in `docs/GAME_RULES.md` § "House rules" (each is
the existing behavior, documented rather than changed).

## Game mechanics audit

- The reducer rejects every out-of-phase or illegal action without mutation;
  bots and the coach only pick from `Reducer.legalActions`.
- The turn loop is a single cancellable task; claim prompts suspend on a
  continuation that `cancelLoop` always resumes, so no task leaks on quit.
- Defect: item 11 (rapid double tap). Fixed with an input lock that holds from
  commit until the engine has applied the move.
- Backgrounding/termination: solo state is saved after every action and resumes
  exactly; multiplayer leaves the table on `.background` (shipped decision).

## Multiplayer audit

- Authority model is clear and sound: one authoritative host, deterministic
  replication, checksums. Devices cannot independently reach different
  outcomes; a diverged peer is overwritten by the host's snapshot.
- Lobby control messages are honoured only from the invited host; peers can
  propose only for their own seat; protocol version gate refuses mixed builds.
- Engine legality changed in this release (item 4), so the protocol version is
  bumped to 3; older builds are refused with an "update both devices" message.
- Gaps fixed: items 9, 10, 16.
- Accepted limits (unchanged, documented): no rejoin, no host migration,
  backgrounding disconnects, full-state replication (trusted table).
- **Not verified:** physical multi-device play. Only one physical iPhone is
  registered and it was offline during the review. `docs/device-test-checklist.md`
  (now including the permission-denied and join-timeout paths) is the gate for
  public launch, not for TestFlight. The in-process loopback
  suite proves the protocol; `docs/device-test-checklist.md` remains the gate
  for public launch.

## AI and difficulty audit

Before: Easy = fumbles 55 % of marginal decisions; Normal = baseline; Hard =
takes break-even pungs and sheds terminals harder. No level reads discards,
melds, or remaining tiles, and none defends.

After (all levels still read only public information plus their own hand —
other concealed hands, concealed kangs of others, and the wall are never read):

- **Easy:** unchanged learner-friendly behavior; never defends.
- **Normal:** a competent casual player — tile efficiency (among equally close
  discards, keeps the hand that accepts the most *unseen* tiles) with an
  occasional deterministic second-best discard (skill 0.8).
- **Hard:** never fumbles; efficiency plus break-even claims plus cost-free
  defense — when an opponent shows three or more exposed sets (or two late in
  the wall), it picks, among equally close and flexible discards, the one
  least likely to complete that opponent's hand.

A first version of Hard defense gave up a step of progress for safety and
lost to Normal head-to-head (474 vs 512 wins). Scoring is markers-only, so
discarding into a win costs nothing; defense was changed to never slow the
hand, and Normal took on a casual-player fumble rate.

Measured results (release build, `MAHJONG_LONG_SIM`):

| Run | Result |
| --- | --- |
| 1,000 hands each, single-difficulty tables (first version) | all ended legally: Easy 744 wins / 256 draws, Normal 999 / 1, Hard 972 / 28 |
| 300 hands each, final tuning | all ended legally: Easy 230 / 70, Normal 297 / 3, Hard 299 / 1 |
| Mixed tables, final tuning (300 hands per pairing: 150 seeds, both seatings) | Hard 224 vs Easy 59 · Normal 200 vs Easy 75 · Hard 169 vs Normal 130 |

Fairness is enforced by a test, not a promise: `DifficultyTests` scrambles
every opponent's concealed hand, other seats' concealed kangs, and the wall,
and proves no bot or coach decision changes.

## Coach audit

Before: legal and deterministic, but it always names the tile, gives four
one-time tips, and no rules reference exists.

After:
- **How to Play** (menu and in-game): ten short lessons — goal, tiles, flowers,
  turns, sets, claiming and priority, kang, winning, scoring, dealer and rounds
  — plus a glossary of the Filipino terms used in the app.
- **Coach modes:** Off / Hints / Full. Hints explains the principle and lets
  the player tap "Show me" before revealing the tile; Full behaves as before.
- **Waits:** when a discard leaves the hand one tile from winning, the coach
  names the winning tiles and how many are still unseen.
- **Result sheet:** shows the winning hand grouped into its five sets and pair,
  with a one-line explanation of each scoring item.

## UI/UX and accessibility audit

- Strengths: corner indices on every tile, never colour alone, VoiceOver board
  overlay, claim prompts name the source, claim-loss toasts, adaptive scaling.
- Fixed: items 6, 13, 14. Reduce Motion now disables sparkles, pulses and the
  pulsing coach ring.
- Remaining: rivers and melds are summarized (not individually navigable) for
  VoiceOver; Dynamic Type does not scale the SpriteKit board (by design, tiles
  scale with screen size instead). Documented.

## Offline reliability

No `URLSession`, no `Network` framework, no analytics, no remote config. Every
feature — start, solo, bots, coach, rules, persistence — works in Airplane
Mode. Nearby play needs local radios only (MultipeerConnectivity works over
peer-to-peer Wi-Fi and Bluetooth with no internet).

## Engineering risks

- Crash surface is small: the only traps are engine invariant preconditions.
- `GameScene` is large (1.1k lines) but stateless; not refactored (no concrete
  defect).
- Determinism is load-bearing; every engine change in this release is covered
  by replay tests.

## App Store risks

| Item | State |
| --- | --- |
| Privacy manifest | Added (`PrivacyInfo.xcprivacy`: no tracking, no data collected, UserDefaults CA92.1) |
| Build/version from build settings | Fixed (1.0 build 2 verified in the built bundle) |
| Local network usage string + Bonjour services | Present |
| Export compliance (`ITSAppUsesNonExemptEncryption = NO`) | Present |
| App icon (default/dark/tinted 1024) and generated launch screen | Present |
| Orientation: landscape only, full screen on iPad | Present |
| Privacy nutrition label | Declare "Data Not Collected" in App Store Connect |
| Age rating | No real-money or simulated-gambling payouts (markers only); answer "None" for simulated gambling |

## Implementation plan

**Phase 1 — Game correctness (engine).** Best-scoring decomposition; no kang
on an empty wall; tests; protocol version 3; `docs/GAME_RULES.md`.

**Phase 2 — Multiplayer reliability.** Surface advertise/browse failures with
Local Network guidance; join timeout; friendlier, named error copy.

**Phase 3 — Coach and AI.** Visible-tile tracker; Normal efficiency; Hard
defense; mixed-table and long simulations; coach waits and Hints mode.

**Phase 4 — UX and game feel.** How to Play screen; winning hand on the result
sheet; input lock; menu layout fixes; Reduce Motion; audio interruption
recovery.

**Phase 5 — Release hardening.** Privacy manifest; version keys; docs; Release
archive; TestFlight upload.

## Verification performed

| Check | Result |
| --- | --- |
| Package tests (`swift test`) | 88 passed |
| App tests (`PinoyMahjong` scheme) | 28 passed |
| UI smoke test (`PinoyMahjongUITests`) | passed: menu, How to Play, Hints coach + Show me, claims taken and passed, rapid double-tap discard, two hands to the result sheet |
| Release build, generic iOS device | succeeded, no warnings |
| Codex code review of the full diff | no actionable findings |
| Physical multi-device multiplayer | **not run** (no second device available) |
| VoiceOver on device | **not run** |

## Post-launch backlog

- Rejoin after a dropped connection and host migration.
- Redacted per-seat state replication (hide concealed hands on the wire).
- Rematch lobby that keeps the same players.
- Lifetime statistics (games, wins, búnot rate, by difficulty).
- Rules presets in UI (no-chow-on-last-tile, kang-as-pung toggle, flower
  variants, siete pares, jokers).
- Individually navigable rivers and melds for VoiceOver.
- Localization (Filipino/Tagalog UI).
- Real recorded tile sounds and illustrated tile art.
