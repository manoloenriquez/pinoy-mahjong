# Shipping a TestFlight build

Bundle identifier: `com.manoloenriquez.PinoyMahjong` · Team: `L8Y7B5Z7EQ`

## Current state (25 December 2026)

Build **1.0 (5)** went up through the `asc` workflow, for internal testers only.
Its app code is the same as 1.0 (4), renewed because that build expires on
30 December 2026. External testers are still on 1.0 (4).

## Earlier state (1 October 2026)

Build **1.0 (2)** was archived and uploaded from this machine with
`xcodebuild -exportArchive -allowProvisioningUpdates` and `destination =
upload`. Xcode's signed-in account supplied cloud-managed distribution
signing, and an App Store provisioning profile for the bundle ID already
existed, so no API key or local Apple Distribution certificate was needed.

What still needs a person in App Store Connect after each upload:

- confirm the build finished processing (5–30 minutes);
- paste the "What to Test" notes (below) into TestFlight;
- add testers or a group.

## One-time setup

1. **Register the bundle ID** if it isn't already: developer.apple.com →
   Certificates, Identifiers & Profiles → Identifiers → + → App IDs → App →
   explicit ID `com.manoloenriquez.PinoyMahjong`.
2. **Create the app record**: appstoreconnect.apple.com → Apps → + → New App.
   Platform iOS, the bundle ID above, and an SKU (any unique string, e.g.
   `pinoy-mahjong-001`).
3. **Get an Apple Distribution certificate**: Xcode → Settings → Accounts →
   sign in on team `L8Y7B5Z7EQ` → Manage Certificates → + → Apple Distribution.
4. **Create an API key** (only needed for the command-line path): App Store
   Connect → Users and Access → Integrations → App Store Connect API → generate
   a team key with the **App Manager** role. The `.p8` downloads **once** —
   save it to `~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8` and note the
   key ID and issuer ID.

## Per release: `asc` workflow

Releases run through the [`asc`](https://github.com/rorkai/App-Store-Connect-CLI) CLI (`brew install asc`), defined in
`.asc/workflow.json`. Run from the repo root.

```bash
asc workflow run check
```

`check` makes an unsigned Release archive: no Apple account, no upload.

```bash
asc workflow run testflight GROUP:"Internal" NOTES:"What changed"
```

`testflight` signs, uploads, waits for processing, then sets the notes and adds the build to that **internal** group
(both optional). It never submits for review and refuses external groups. It uploads for real: agents ask the owner first.

- Once per Mac: `asc auth login` with an App Manager team key, and Xcode signed in to the team (it does the signing).
- Once per app: create the app record on the App Store Connect website.
- It stops on uncommitted changes. `ALLOW_DIRTY:1` overrides that; agents need the owner's OK to use it.
- The build number is set for the archive automatically (highest build in App Store Connect + 1). The version comes from `MARKETING_VERSION`.
- If a run fails, fix the cause and add `--resume RUN_ID` (printed on failure). It won't upload the same build twice.
  A fresh run makes a new build. After changing code, start fresh.

## Per release: by hand

### 1. Bump the build number

`CURRENT_PROJECT_VERSION` in `PinoyMahjong/project.yml` must be unique for a
given `MARKETING_VERSION`. The last upload was `1.0 (5)`; the next must be 6 or
higher. (Before 1.0 (2) the generated Info.plist hardcoded build 1, so bumps
were silently ignored — `project.yml` now maps both keys to build settings.
Check `CFBundleVersion` in the archived app if in doubt.)

```bash
cd PinoyMahjong && xcodegen generate
```

### 2. Verify before shipping

```bash
cd MahjongKit && swift test
```

```bash
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjong -destination 'platform=iOS Simulator,id=<UDID>' test CODE_SIGNING_ALLOWED=NO
```

### 3. Ship it

**The simple path (recommended for the first upload)** — Xcode handles
certificate and profile creation, and prompts through anything missing:
Product → Archive → Organizer → Distribute App → App Store Connect → Upload.

**The command-line path** (used for 1.0 (2); works with Xcode's signed-in
account, no API key needed when `destination` is `upload`):

```bash
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjong -configuration Release -destination 'generic/platform=iOS' -archivePath build/PinoyMahjong.xcarchive archive -allowProvisioningUpdates
```

```bash
xcodebuild -exportArchive -archivePath build/PinoyMahjong.xcarchive -exportOptionsPlist PinoyMahjong/exportOptions.plist -exportPath build/export -allowProvisioningUpdates -authenticationKeyPath ~/.appstoreconnect/private_keys/AuthKey_KEYID.p8 -authenticationKeyID KEYID -authenticationKeyIssuerID ISSUER_ID
```

```bash
xcrun altool --upload-app -f build/export/PinoyMahjong.ipa -t ios --apiKey KEYID --apiIssuer ISSUER_ID
```

Setting `destination` to `upload` in `exportOptions.plist` makes the export
step upload directly, collapsing the last two commands into one.

### 4. After upload

- Processing takes roughly 5 to 30 minutes before the build appears.
- Export compliance is already answered by
  `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption: false`, so there is no prompt.
- **Internal testers** (up to 100, on your team) get the build as soon as
  processing finishes.
- **External testers** need a Beta App Review first, plus a description of
  what to test and a contact email. Review is usually under 24 hours.

## App Store submission

Listing drafts are in `metadata/`. Nothing is sent until someone runs these;
agents ask the owner first. Preview with:

```bash
asc metadata plan --app 6792544518 --version 1.0 --dir ./metadata --include localizations,categories,age-rating,review-information
```

Before submitting:

1. Merge to `main`, so the privacy and support links in the listing open.
2. Upload a new build (6 or higher) and attach it to version 1.0.
3. Apply the metadata, then upload the screenshots in `store-screenshots/`
   (6.9″ iPhone and 13″ iPad).
4. In App Store Connect: price and availability, copyright, content rights
   (no third-party content), App Privacy → "Data Not Collected" → Publish, and
   the review contact's name, phone and email.
5. `asc validate` should report no blockers.

## What to Test — next build

```
New in this build:
• The table is redrawn: tiles are no longer stretched, and names, scores and exposed sets stay readable late in a hand, on every iPhone and iPad size.
• Nearby play recovers by itself when a message is lost, and says clearly when a table closes. The screen stays on while you wait.
• New Game asks before replacing a saved game.
• Coach no longer waits on tiles that are already gone.
• About & Privacy on the main menu.

Please try: long hands with several claims; Host/Join with two or more devices, including the host ending the game from the result screen.
Nearby play needs the same app build on every device.
```

## What to Test — 1.0 (2)

Paste into TestFlight → Test Information → What to Test:

```
New in this build:
• How to Play: ten short illustrated lessons plus a glossary (main menu, or the ? button in game).
• Coach now has Hints (explains the idea, tap Show me for the tile) and Full. It tells you which tiles you're waiting on.
• The result screen shows the winning hand as five sets and a pair and explains each point.
• Scoring fix: a hand that can be read more than one way now gets the higher score.
• Rules fix: no Kang when the wall is empty.
• Bots: Normal and Hard read the table (discards and exposed sets); Hard also plays defensively. No bot sees hidden tiles.
• Nearby play: clearer messages, a Settings shortcut when Local Network is off, and joins that never get stuck.

Please try: a game with Coach on Hints; Host/Join with two or more devices (see if anything stalls or disagrees between devices); turning Local Network off for the app and opening Host/Join; VoiceOver on the board.
Nearby play needs the same app build on every device.
```

## Worth testing in this build

Two areas cannot be verified in the simulator and remain the gate for a
public release:

- Nearby multiplayer on real hardware — run `docs/device-test-checklist.md`.
- VoiceOver on the board, including the adjustable hand element.
