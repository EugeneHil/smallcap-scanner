#!/bin/zsh
# End-to-end smoke test of the real app bundle, fully offline and autonomous.
#
# Builds the app (with the offline e2e harness compiled in via -D SCANNER_E2E,
# which the normal make-app.sh leaves out), runs the unit tests, then launches
# the built bundle twice:
#   1. "full"          — the whole scenario against fixture data (no network):
#                        boot, premarket refresh, filters, sorting, mode
#                        switch, persistence, marking picker, error path,
#                        pause, restore.
#   2. "relaunch-check"— a fresh process restores the state the first launch
#                        persisted, then cleans up its defaults suite.
#
# The app itself performs every check and exits 0/1; the script collects the
# exit codes and writes reports to build/e2e/. The Keychain and the user's
# own defaults domain are never touched (in-memory cookie store, dedicated
# defaults suite).
#
# Usage: scripts/e2e-test.sh [--skip-build] [--skip-unit-tests]
#   --skip-build       reuse the existing build/SmallCap Scanner.app
#   --skip-unit-tests  skip swift test

set -euo pipefail

cd "$(dirname "$0")/.."

APP_DIR="build/SmallCap Scanner.app"
BIN="$APP_DIR/Contents/MacOS/SmallCapScanner"
FIXTURES="Tests/SmallCapScannerCoreTests/Fixtures"
SUITE="SmallCapScannerE2E"
OUT="build/e2e"
TIMEOUT=120

RUN_E2E=1
BUILD=1
UNIT=1
for arg in "$@"; do
  case $arg in
    --skip-build) BUILD=0 ;;
    --skip-unit-tests) UNIT=0 ;;
    *) echo "unknown option: $arg"; exit 2 ;;
  esac
done

fail() { echo "FAIL: $1"; exit 1; }

# Kill only harness-launched app instances (their argv carries -e2eReportPath);
# a manually running app is left alone.
cleanup() {
  pkill -f "MacOS/SmallCapScanner -e2eReportPath" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

if (( BUILD )); then
  echo "== swift build"
  swift build || fail "swift build"
fi

if (( UNIT )); then
  echo "== swift test"
  swift test || fail "swift test"
fi

if (( BUILD )); then
  echo "== make-app (e2e build)"
  SCANNER_E2E=1 scripts/make-app.sh || fail "make-app.sh"
fi
[[ -x "$BIN" ]] || fail "app binary missing: $BIN (run without --skip-build)"

mkdir -p "$OUT"

# Launch the app binary directly (not via `open`) so the exit code reaches the
# script; the window still shows because this is the real bundle process.
run_launch() {
  local label=$1 report="$OUT/report-$1.json"
  shift
  rm -f "$report"
  "$BIN" -e2eReportPath "$report" "$@" > "$OUT/run-$label.log" 2>&1 &
  local pid=$!
  local waited=0
  while kill -0 "$pid" 2>/dev/null; do
    if (( waited >= TIMEOUT )); then
      kill -9 "$pid" 2>/dev/null || true
      echo "--- last output of $label:"; tail -5 "$OUT/run-$label.log" || true
      fail "$label did not finish within ${TIMEOUT}s"
    fi
    sleep 1
    (( waited += 1 ))
  done
  wait "$pid"
  local rc=$?
  [[ -f "$report" ]] || fail "$label produced no report ($OUT/run-$label.log)"
  echo "-- $label exit code: $rc (report: $report)"
  return $rc
}

echo "== e2e launch 1: full scenario"
run_launch full -e2eFixtureDir "$FIXTURES" -e2eScenario full -e2eDefaultsSuite "$SUITE" \
  || { echo "--- checks:"; cat "$OUT/report-full.json"; exit 1; }

echo "== e2e launch 2: relaunch-check scenario"
run_launch relaunch -e2eFixtureDir "$FIXTURES" -e2eScenario relaunch-check -e2eDefaultsSuite "$SUITE" \
  || { echo "--- checks:"; cat "$OUT/report-relaunch.json"; exit 1; }

# Safety net in case a launch aborted before its own cleanup.
defaults delete "$SUITE" >/dev/null 2>&1 || true
rm -f "$HOME/Library/Preferences/$SUITE.plist"

echo "== PASS: e2e complete"
exit 0
