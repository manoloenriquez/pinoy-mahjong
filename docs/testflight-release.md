# Shipping a TestFlight build

The repo builds a valid App Store archive today, but this machine has no
credentials to sign or upload one. The one-time setup below needs an Apple ID
sign-in, so it has to be done by a person; everything after it is scriptable.

Bundle identifier: `com.manoloenriquez.PinoyMahjong` · Team: `L8Y7B5Z7EQ`

## What's missing right now

| Requirement | State | Where it comes from |
| --- | --- | --- |
| Apple Distribution certificate | **absent** (only an Apple Development cert) | Xcode → Settings → Accounts |
| App Store provisioning profile | **absent** (no profiles installed) | issued automatically on first signed archive |
| App Store Connect app record | unknown, likely absent | appstoreconnect.apple.com |
| App Store Connect API key | **absent** | App Store Connect → Users and Access |
| Release archive builds | **verified** — `ARCHIVE SUCCEEDED`, 1.0 (1) | this repo |
| App icons, export-compliance key | **present** | `Assets.xcassets`, `project.yml` |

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

## Per release

### 1. Bump the build number

`CURRENT_PROJECT_VERSION` in `PinoyMahjong/project.yml` must be unique for a
given `MARKETING_VERSION`. It is `1.0 (1)` right now, which is fine for the
first-ever upload; every upload after that needs the build incremented.

```bash
cd PinoyMahjong && xcodegen generate
```

### 2. Verify before shipping

```bash
cd MahjongKit && swift test
```

```bash
xcodebuild -project PinoyMahjong/PinoyMahjong.xcodeproj -scheme PinoyMahjong -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test CODE_SIGNING_ALLOWED=NO
```

### 3. Ship it

**The simple path (recommended for the first upload)** — Xcode handles
certificate and profile creation, and prompts through anything missing:
Product → Archive → Organizer → Distribute App → App Store Connect → Upload.

**The command-line path**, once the API key exists:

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

## Worth testing in this build

It is the first build carrying the 9 September changes, and two of them cannot
be verified in the simulator:

- Nearby multiplayer on real hardware — run `docs/device-test-checklist.md`.
- VoiceOver on the board, including the adjustable hand element.
