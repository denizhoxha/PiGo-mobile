# PiGo Mobile: release manual

How to ship a PiGo Mobile release: bump the version, run the gate tests, put the build on
TestFlight, publish the GitHub release, and (when you say so) send it to App Review.
Everything runs from your Mac with the scripts in this folder.

The repo is standalone: [denizhoxha/PiGo-mobile](https://github.com/denizhoxha/PiGo-mobile).
The app talks to [pi-dashboard](https://github.com/BlackBeltTechnology/pi-agent-dashboard)
(the server) through its public API; the server is a separate project.

> **History:** this folder grew out of a daily upstream-sync operator pipeline from when the
> app lived in the `ios/` folder of a pi-agent-dashboard fork (now archived, history kept
> there). The sync steps (old `01`–`04`, `daily.sh`) are gone; releases are cut from this
> repo on its own schedule.

## The scripts

| Script | What it does |
|---|---|
| `05-release.sh [patch\|minor\|major]` | Bump version via a PR, run the gate tests, build, upload to TestFlight, publish the GitHub release `mobile-vX.Y.Z` |
| `06-testflight.sh [--version V --build N]` | Wait for Apple's processing, set "what to test", hand the build to the internal + external groups, put the tester link on the GitHub release |
| `07-production.sh [--submit] [--version V --build N]` | Stage the App Store version (store text, screenshots, price, availability, age rating, review notes, build) — with `--submit`, send it to App Review |
| `08-ship.sh` | `05` → `06` → `07 --submit --replace-in-review` in one go; stops at the first failure |
| `screenshots.sh` | Retake the store screenshots from the demo (6.9" iPhone + 13" iPad, Midnight theme) |
| `asc.mjs` | App Store Connect API client: `check`, `status`, `wait-build`, `testflight`, `production`, `invite` |
| `lib.sh` | Shared settings + helpers (repo, team id, simulators, test runners). Never run directly |

## One-time setup (new machine)

1. Install the tools: Xcode, plus `brew install xcodegen gh jq`.
2. Log in: `gh auth login`. You need push rights to `denizhoxha/PiGo-mobile`.
3. In Xcode, open Settings, then Accounts, and sign in with the Apple account of team
   `986M64XB5H`. Releases upload to TestFlight with it.
4. At least one iPhone simulator and one iPad simulator must be installed. To choose
   another, set `PI_SIM="iPhone 18 Pro"` / `PI_SIM_IPAD="iPad Pro 13-inch (M5)"`.
5. **App Store Connect API key.** Steps `06` and `07` and `asc.mjs` use it.
   1. Go to [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api), then Users and Access, then Integrations, then Team Keys. Generate a key named `pigo-release` with the **App Manager** role.
   2. Download `AuthKey_<KEYID>.p8`. Apple lets you download it only once. Move it to `~/.appstoreconnect/private_keys/`.
   3. Create `~/.appstoreconnect/pigo.env`. It stays outside the repo and is never committed:
      ```bash
      ASC_KEY_ID=ABC123XYZ9            # "Key ID" column
      ASC_ISSUER_ID=69a6de7e-...        # "Issuer ID" above the key list
      ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_ABC123XYZ9.p8
      REVIEW_CONTACT_FIRST=Deniz        # App Review + TestFlight contact
      REVIEW_CONTACT_LAST=Hoxha
      REVIEW_CONTACT_EMAIL=you@example.com
      REVIEW_CONTACT_PHONE=+43...
      ```
   4. Check it with `node ios/ops/asc.mjs check`. It should print `APP_NAME=PiGo Mobile` and `RESULT: OK`.
6. **Two things Apple only lets you set on its website** (once, before the first App Store submission):
   - **App Privacy:** PiGo Mobile, then App Privacy, then Get Started. Answer "No, we do not collect data from this app", then Publish.
   - **EU trader status:** Business, then Agreements, then Digital Services Act. Declare yourself a non-trader for a free hobby app, or a trader.

## Cutting a release

```bash
cd ~/Documents/workspace/PiGo-mobile
ios/ops/05-release.sh          # patch bump: 1.0.12 (build 14), for example
```

What `05-release.sh` does, in order:

1. Reads `MARKETING_VERSION` + `CURRENT_PROJECT_VERSION` from `ios/project.yml`, bumps
   (patch by default; `minor`/`major` as the argument). The very first release in a repo
   ships the current version without a bump.
2. Runs the gate tests: unit + UI tests on an iPhone, then the UI tests on an iPad.
   If any fail, nothing is bumped, uploaded or published.
3. Builds the Release simulator `.app` and zips it as the GitHub release asset.
4. Commits the version bump, opens a PR, squash-merges it (`release/mobile-vX.Y.Z` branch).
5. Archives and uploads the build to TestFlight (`PI_TESTFLIGHT=0` skips the upload).
6. Publishes the GitHub release `mobile-vX.Y.Z` with the notes (below) and the asset.

**Polished release notes:** put `ios/AppStore/release-notes/<version>.md` in the repo before
releasing; `05` puts it at the top of the GitHub release (the auto-generated build details
and the commit list follow).

**One command, build to App Review:** `ios/ops/08-ship.sh` runs `05` → `06` → `07 --submit`.
Don't use the checkout or the simulators while it runs; the gate tests drive them.

## TestFlight

```bash
ios/ops/06-testflight.sh    # uses the last 05-release.sh run
```

Waits for Apple to finish processing, sets "what to test", gives the build to the internal
group (`My devices` — installs at once) and the external group (`Beta testers` — public link,
after Apple's beta review), then adds the tester link to the GitHub release. Links are written
to `ios/ops/out/links.env`. If Apple is slow, run it again later; it continues where it stopped.

## App Store (production)

```bash
ios/ops/07-production.sh            # stage everything, review it in App Store Connect
ios/ops/07-production.sh --submit   # send it to App Review
```

Pushes the store text from `ios/AppStore/metadata.json` (name, subtitle, description,
keywords, **privacy policy + support URLs**, review notes), the committed screenshots, the
price (Free), availability (every country except `excludeTerritories` — China mainland needs
an ICP filing), the age rating, and attaches the build. With `--submit` it goes to App
Review; the app releases automatically after approval.

- Until the EU trader status (Digital Services Act) is declared, add `--exclude-eu`.
- A version still **waiting** for review can be swapped for a newer build with
  `--replace-in-review` (never used on a version Apple has started reviewing).
- `node ios/ops/asc.mjs status` shows every build, the review states and the tester links.

```mermaid
flowchart LR
  R["05-release.sh<br/>build + upload"] --> T["06-testflight.sh"]
  T --> I["Internal group 'My devices'<br/>installs at once"]
  T --> E["External group 'Beta testers'<br/>public link after beta review"]
  E -- "owner: looks good" --> P["07-production.sh --submit"]
  P --> A["App Review"] --> S["App Store<br/>auto-release on approval"]
```

| Who | How they get PiGo Mobile |
|---|---|
| You, on your iPhone or iPad | Install **TestFlight** from the App Store and sign in with the developer Apple ID. Every new build appears there automatically. |
| Friends and testers | Send them the **public link** (`TESTFLIGHT_PUBLIC_LINK` in `ios/ops/out/links.env`, also on each GitHub release). |
| Everyone | `07-production.sh --submit`. After App Review approves it, the app is live at `APP_STORE_LINK`. |

When the UI changes, retake the store screenshots with `ios/ops/screenshots.sh`. Check the
PNGs and commit them; step `07` uploads whatever is committed and skips the upload when
nothing changed.

## Troubleshooting

| `ERROR:` says | Fix |
|---|---|
| `working tree has uncommitted changes` | Run `git status`, then commit or discard the changes. The scripts never stash. |
| `tests failed` / `release build failed` / `iPad UI tests failed` | Read the log file it names in `ios/ops/out/` |
| `gh is not logged in` | Run `gh auth login` |
| `no …/pigo.env` / `ASC_KEY_ID … not set` / `API key file not found` | Do one-time setup step 5 |
| `build … still PROCESSING after 3600s` | Apple is slow. Run `06-testflight.sh` again later. It continues where it stopped. |
| `App Store submission refused: …` | Read Apple's reason. It's usually a one-time web item (setup step 6) or a missing screenshot size. |
| `version … is WAITING_FOR_REVIEW` | A version is already in review. Wait, or remove it from review in App Store Connect (or rerun with `--replace-in-review`). |
| `TestFlight upload failed` | Open `ios/ops/out/upload.log`. Usually Xcode is not signed in (Xcode, then Settings, then Accounts), or the build number was already used. |
| `no iPhone simulator installed` | Xcode, then Settings, then Components, then install an iOS simulator |

## Files

| File | Purpose |
|---|---|
| `05-release.sh` … `08-ship.sh` | The release steps |
| `lib.sh` | Shared settings: repo, team id, simulators, test runners |
| `asc.mjs` | App Store Connect API client used by `06` and `07` |
| `screenshots.sh` | Retakes the App Store screenshots from the demo |
| `../AppStore/metadata.json` | Store and TestFlight text: name, description, keywords, URLs, review notes |
| `out/` | Per-run output, git-ignored: logs, `release.env`, `links.env` |