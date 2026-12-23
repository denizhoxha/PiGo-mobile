# PiGo Mobile — iOS app for pi-dashboard

**[PiGo Mobile](https://apps.apple.com/at/app/pigo-mobile/id6850229576)** is a native SwiftUI
companion app for [pi-dashboard](https://github.com/BlackBeltTechnology/pi-agent-dashboard):
follow and steer your pi coding-agent sessions from your iPhone or iPad. It connects to the
dashboard server you run yourself, through its public API — no server changes, no accounts,
no analytics.

| | |
|---|---|
| **App Store** | <https://apps.apple.com/at/app/pigo-mobile/id6850229576> |
| **What it does** | Live sessions, streaming chat, steer/queue/stop, answer agent questions, themes, iPad support |
| **Privacy** | [ios/AppStore/PRIVACY.md](ios/AppStore/PRIVACY.md) — no data collected, stored or shared |
| **Docs** | [Pairing guide](ios/docs/PAIRING.md) · [Sessions guide](ios/docs/SESSIONS.md) · [App details](ios/README.md) |
| **Releases** | Scripted pipeline in [ios/ops/](ios/ops/README.md) (TestFlight + App Store via App Store Connect API) |

## Repository layout

Everything app-related lives under `ios/`:

```
ios/
├── PiDashboard/          # the app (SwiftUI, iOS 17+)
├── PiDashboardTests/     # unit tests
├── PiDashboardUITests/   # UI tests (gate releases)
├── AppStore/             # store text, privacy policy, icons, screenshots, release notes
├── docs/                 # user guides (pairing, sessions) with screenshots
├── ops/                  # release pipeline: sync → assess → release → TestFlight → production
├── project.yml           # XcodeGen spec — the source of truth for the Xcode project
└── README.md             # app details: features, build, pairing, protocol
```

The app that ships is **PiGo Mobile** (**PiGo** on the Home Screen); the Xcode target/scheme
keeps the historical monorepo name `PiDashboard` — a build label, not the product name.

## Build

Requirements: Xcode 15.3+ (iOS 17 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
cd ios
xcodegen generate
open PiDashboard.xcodeproj
```

Tests:

```bash
xcodebuild test -scheme PiDashboard -destination 'platform=iOS Simulator,name=iPhone 15'
```

## License

[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) — MIT-style terms for everyone except
Anthropic, PBC. See [the-shop/mitnc](https://github.com/the-shop/mitnc) for the rationale.

Built on the protocol of pi-dashboard by BlackBelt Technology and its contributors (MIT).
PiGo Mobile is an independent, free app and is not affiliated with Apple.