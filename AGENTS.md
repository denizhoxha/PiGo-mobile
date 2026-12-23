# PiGo Mobile — agent notes

Native SwiftUI iOS client for the pi-dashboard server. The app is **PiGo Mobile** (Home Screen
name **PiGo**); the Xcode target is still `PiDashboard` because that is what ships to the App
Store. Everything lives under `ios/`.

## Identity (do not change casually)

- Bundle id: `com.gitrealm.pimobile` — must stay identical or App Store updates break
- Apple team: never committed — `PI_TEAM_ID` comes from `~/.appstoreconnect/pigo.env`
  (signing + TestFlight uploads); `ios/project.yml` keeps `DEVELOPMENT_TEAM` empty on purpose
- Version/build: `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `ios/project.yml`
- Store text source of truth: `ios/AppStore/metadata.json` (pushed by `ios/ops/asc.mjs`)
- The server lives in a separate project
  ([BlackBeltTechnology/pi-agent-dashboard](https://github.com/BlackBeltTechnology/pi-agent-dashboard))
  and is consumed only through its public HTTP/WebSocket API.

## Stack

- Swift 5.10, SwiftUI, iOS 17+ (iPhone + iPad), no third-party dependencies
- XcodeGen (`ios/project.yml`) generates `PiDashboard.xcodeproj` — never hand-edit the project file
- Tests: XCTest unit tests (`PiDashboardTests/`) + UI tests (`PiDashboardUITests/`, gate releases)

## Commands

```bash
cd ios
xcodegen generate                 # regenerate PiDashboard.xcodeproj after changing project.yml or files
open PiDashboard.xcodeproj       # open in Xcode
xcodebuild test -scheme PiDashboard -destination 'platform=iOS Simulator,name=iPhone 15'   # unit + UI tests
```

Release pipeline (TestFlight / App Store): `ios/ops/README.md` — `05-release.sh` (bump +
gate tests + TestFlight upload + GitHub release), `06-testflight.sh`, `07-production.sh`
(`--submit` for App Review), `08-ship.sh` for the whole flow, `asc.mjs` as the App Store
Connect API client.

## Layout

- `ios/PiDashboard/App/` — app entry point
- `ios/PiDashboard/Core/` — networking (REST + pairing), security (Keychain, Ed25519 pinning),
  live (WebSocket, `DashboardStore`, `TranscriptReducer`, demo script, project setup), models
- `ios/PiDashboard/DesignSystem/` — five themes (Midnight default, Ocean, Coral, Saffron, Rose)
- `ios/PiDashboard/Features/` — SwiftUI screens: Pairing, Sessions, Chat, Settings
- `ios/AppStore/` — listing, privacy policy, icons, screenshots, release notes
- `ios/docs/` — user guides with screenshots
- `ios/ops/` — release scripts + App Store Connect CLI (`asc.mjs`)

## Conventions

- Protocol decoding is dynamic (`JSONValue`); unknown frames/fields must be ignored so new
  dashboard releases keep working. Upstream source of truth:
  `packages/shared/src/browser-protocol.ts` in the pi-dashboard repo.
- Secrets (bearer tokens, keys) live in the Keychain only — never in UserDefaults or logs.
  UserDefaults holds only non-sensitive prefs (e.g. selected server id, display prefs).
- Historical release notes in `ios/AppStore/release-notes/` are immutable records — do not
  rewrite their links or text.
- Changes to `ios/AppStore/metadata.json` ship to the App Store on the next release run —
  keep `ios/AppStore/LISTING.md` in sync for humans.