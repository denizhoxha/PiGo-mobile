# shellcheck shell=bash disable=SC2034
# Shared settings + helpers for the PiGo Mobile release scripts.
# Sourced by every step script; never run directly.
set -euo pipefail

# Steps switch branches; run from a stable copy so a checkout can never
# rewrite the script that is executing.
if [ -z "${PI_OPS_STABLE:-}" ]; then
  _src="$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)"
  _bin="${TMPDIR:-/tmp}/pi-mobile-ops/bin"
  rm -rf "$_bin"; mkdir -p "$_bin"; cp "$_src"/*.sh "$_src"/*.mjs "$_bin"/
  PI_OPS_STABLE=1 exec bash "$_bin/$(basename "${BASH_SOURCE[1]}")" "$@"
fi
BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

FORK="${PI_FORK:-denizhoxha/PiGo-mobile}"
UPSTREAM_REPO="${PI_UPSTREAM:-BlackBeltTechnology/pi-agent-dashboard}"   # the server the app talks to
APP_BRANCH="main"           # PiGo Mobile — the default branch
TAG_PREFIX="mobile-v"

REPO="$(git rev-parse --show-toplevel)"
OPS="$REPO/ios/ops"
OUT="$OPS/out"
export PI_STORE="$REPO/ios/AppStore"
WORK="${TMPDIR:-/tmp}/pi-mobile-ops"
mkdir -p "$OUT" "$WORK"

# App Store Connect API credentials + review contact — kept outside the repo.
ASC_ENV="${PI_ASC_ENV:-$HOME/.appstoreconnect/pigo.env}"
if [ -f "$ASC_ENV" ]; then set -a; . "$ASC_ENV"; set +a; fi
# after sourcing pigo.env, so PI_TEAM_ID from it is visible here
TEAM_ID="${PI_TEAM_ID:-}"             # Apple Developer team — set PI_TEAM_ID in ~/.appstoreconnect/pigo.env
RELEASE_ENV="$OUT/release.env"   # written by 05-release.sh, read by 06/07

say()  { printf '\033[1m==> %s\033[0m\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; echo "RESULT: ERROR"; exit 1; }
result() { echo "RESULT: $1"; }

need_tools() {
  local t
  for t in git gh jq xcodegen xcodebuild xcrun; do
    command -v "$t" >/dev/null || die "missing tool: $t"
  done
  gh auth status >/dev/null 2>&1 || die "gh is not logged in (run: gh auth login)"
}

need_clean_tree() {
  [ -z "$(git -C "$REPO" status --porcelain --untracked-files=no)" ] \
    || die "working tree has uncommitted changes — commit or discard them first"
}

need_asc() {
  command -v node >/dev/null || die "missing tool: node"
  [ -f "$ASC_ENV" ] || die "no $ASC_ENV — create the App Store Connect API key (ios/ops/README.md, one-time setup)"
}

# Version + build to ship: --version/--build args, else the last 05-release.sh run.
load_release() {
  RV=""; RB=""
  while [ $# -gt 0 ]; do
    case "$1" in --version) RV="$2"; shift 2 ;; --build) RB="$2"; shift 2 ;; *) shift ;; esac
  done
  if [ -z "$RV" ] && [ -f "$RELEASE_ENV" ]; then
    # shellcheck disable=SC1090
    . "$RELEASE_ENV"; RV="$RELEASE_VERSION"; RB="$RELEASE_BUILD"
  fi
  [ -n "$RV" ] && [ -n "$RB" ] || die "no release recorded — run 05-release.sh first or pass --version X --build N"
}

# Simulator used for tests. Override with PI_SIM="iPhone 17 Pro".
sim_destination() {
  local name="${PI_SIM:-iPhone 18 Pro}"
  if ! xcrun simctl list devices available | grep -q "    $name ("; then
    name="$(xcrun simctl list devices available -j \
      | jq -r '[.devices[][] | select(.name|startswith("iPhone"))][0].name')"
    [ -n "$name" ] && [ "$name" != "null" ] || die "no iPhone simulator installed"
  fi
  echo "platform=iOS Simulator,name=$name"
}

# iPad for the UI tests. Override with PI_SIM_IPAD="iPad Pro 13-inch (M5)".
ipad_destination() {
  local name="${PI_SIM_IPAD:-iPad Pro 11-inch (M5)}"
  if ! xcrun simctl list devices available | grep -q "    $name ("; then
    name="$(xcrun simctl list devices available -j \
      | jq -r '[.devices[][] | select(.name|startswith("iPad"))][0].name')"
    [ -n "$name" ] && [ "$name" != "null" ] || die "no iPad simulator installed"
  fi
  echo "platform=iOS Simulator,name=$name"
}

# The UI tests (the app driven in the simulator: streaming, view options) on the iPad too.
run_ipad_ui_tests() {
  local root="$1" log="$2"
  ( cd "$root/ios" && xcodebuild test -project PiGoMobile.xcodeproj -scheme PiGoMobile \
         -destination "$(ipad_destination)" -only-testing:PiGoMobileUITests \
         -derivedDataPath "$WORK/DerivedData" ) >"$log" 2>&1
}

# Run xcodegen + unit tests + UI tests (iPhone) in the given checkout. Log goes to $2.
run_ios_tests() {
  local root="$1" log="$2"
  ( cd "$root/ios" && xcodegen generate --quiet >/dev/null \
    && xcodebuild test -project PiGoMobile.xcodeproj -scheme PiGoMobile \
         -destination "$(sim_destination)" \
         -derivedDataPath "$WORK/DerivedData" ) >"$log" 2>&1
}
