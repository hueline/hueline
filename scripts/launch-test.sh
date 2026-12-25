#!/usr/bin/env bash
# Starts a finished Hueline.app and checks that it opens, keeps running and does
# not crash. Used by .github/workflows/launch-test.yml on older macOS versions.
# It says nothing about how Hueline looks.
#
# Runs only on a GitHub Actions machine: it quits Hueline and changes its theme.
#
# Usage: scripts/launch-test.sh <Hueline.app> <folder for the results>
set -euo pipefail

fail() { echo "ERROR: $*" >&2; exit 1; }

[ "${GITHUB_ACTIONS:-}" = "true" ] || fail "Only for GitHub Actions: this quits Hueline and changes its settings"
[ $# -eq 2 ] || fail "Usage: $0 <Hueline.app> <folder for the results>"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$1"
OUT="$2"
BUNDLE_ID="io.github.hueline.Hueline"
# How long Hueline has to keep running after each start, in seconds.
RUN_TIME=30
THEME_NAME="Ocean"
THEME_ID="ocean"

[ -d "$APP" ] || fail "No app at $APP"
mkdir -p "$OUT"
TOOL="$OUT/launch-test"
swiftc "$ROOT/scripts/LaunchTest/main.swift" -o "$TOOL"

START="$(date '+%Y-%m-%d %H:%M:%S')"
MARKER="$OUT/started"
touch "$MARKER"

PID=""
FAILED=0
ROWS=""

# Notes one result: "yes", "slow (... s)", "NO" or "not tried".
note() {
  echo "    $1: $2"
  ROWS="$ROWS| $1 | $2 |
"
  if [ "$2" = "NO" ]; then FAILED=1; fi
}

# Runs the tool and notes the result under the name in $1. Without the
# accessibility permission nothing was tried, so nothing has failed. If the tool
# finds nothing within its 10 seconds, this shows what Hueline is busy with and
# tries for up to a minute more: "slow" is not the same as "never".
check() {
  local name="$1" status=0 begin="$SECONDS"
  shift
  "$TOOL" "$@" || status=$?
  if [ "$status" -eq 1 ] && is_running; then
    print_activity
    while [ "$status" -eq 1 ] && is_running && [ $((SECONDS - begin)) -lt 70 ]; do
      status=0
      "$TOOL" "$@" || status=$?
    done
    # Hueline ended between two tries. A crash would leave a report.
    if [ "$1" = "quit" ] && ! is_running; then status=0; fi
    if [ "$status" -eq 0 ]; then
      note "$name" "slow ($((SECONDS - begin)) s)"
      return 0
    fi
  fi
  case "$status" in
    0) note "$name" "yes" ;;
    2) note "$name" "not tried" ;;
    *) note "$name" "NO" ;;
  esac
  return "$status"
}

# What Hueline's main thread is doing right now. A blocked one shows the call it
# is waiting for.
print_activity() {
  echo "    Main thread of Hueline:"
  sample "$PID" 2 -mayDie -file "$OUT/sample.txt" >/dev/null 2>&1 || true
  # Only the first thread: from "Call graph:" to the second "Thread_" line.
  awk '/^Call graph:/ { on = 1; next }
       on && (/^    [0-9]+ Thread_/ && ++threads > 1 || /^$/) { exit }
       on' "$OUT/sample.txt" 2>/dev/null | head -n 200 | cut -c 1-200 || true
}

is_running() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; }

screenshot() { screencapture -x "$OUT/$1.png" 2>/dev/null || echo "    No screenshot ($1)"; }

# Starts Hueline and watches it for RUN_TIME seconds. $1: name of the start.
start() {
  local second
  echo "==> $1"
  PID=""
  open "$APP" || true
  for second in 1 2 3 4 5 6 7 8 9 10; do
    PID="$(pgrep -x Hueline || true)"
    if [ -n "$PID" ]; then break; fi
    sleep 1
  done
  sleep "$RUN_TIME"
  if is_running; then
    note "$1: running after $RUN_TIME s" "yes"
  else
    note "$1: running after $RUN_TIME s" "NO"
    return 1
  fi
}

saved_theme() { defaults read "$BUNDLE_ID" selectedTheme 2>/dev/null || true; }

first_start() {
  start "First start" || return 0
  check "Menu bar icon" icon "$PID" || true
  check "Overlay behind the menu bar" overlay "$PID" || true
  screenshot 1-started

  if check "Panel opens" panel "$PID"; then
    sleep 1
    screenshot 2-panel
    "$TOOL" theme "$PID" "$THEME_NAME" || true
    sleep 2
    if [ "$(saved_theme)" = "$THEME_ID" ]; then note "Theme changes" "yes"; else note "Theme changes" "NO"; fi
    screenshot 3-theme
  else
    note "Theme changes" "not tried"
  fi

  # Opening Hueline again while it runs shows its settings.
  open "$APP" || true
  check "Settings window opens" settings "$PID" || true
  sleep 1
  screenshot 4-settings

  if is_running; then note "Still running afterwards" "yes"; else note "Still running afterwards" "NO"; fi
  check "First start: quits normally" quit "$PID" || true
}

second_start() {
  # A Hueline that did not quit must not pass for a second start.
  pkill -x Hueline 2>/dev/null || true
  sleep 2
  start "Second start" || return 0
  check "Second start: overlay" overlay "$PID" || true
  screenshot 5-second-start
  check "Second start: quits normally" quit "$PID" || true
}

# What crashed and where, without the identifiers a full report contains.
print_crash() {
  python3 -I - "$1" <<'PY' || echo "    The report cannot be read"
import json, sys
with open(sys.argv[1], encoding="utf-8") as file:
    file.readline()
    report = json.load(file)
print("    Exception:", json.dumps(report.get("exception")))
print("    Termination:", json.dumps(report.get("termination")))
for lines in (report.get("asi") or {}).values():
    for line in lines:
        print("    Message:", line)
images = report.get("usedImages", [])
thread = report.get("threads", [])[report.get("faultingThread", 0)]
for frame in thread.get("frames", [])[:30]:
    image = images[frame["imageIndex"]].get("name", "?")
    print("     ", image, frame.get("symbol", hex(frame.get("imageOffset", 0))))
PY
}

look_for_crashes() {
  local report count=0
  echo "==> Crash reports"
  # macOS writes a report a few seconds after the crash.
  sleep 10
  while IFS= read -r report; do
    count=$((count + 1))
    echo "    ${report##*/}"
    print_crash "$report"
  done < <(find "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports \
    -name 'Hueline*' -newer "$MARKER" 2>/dev/null || true)
  if [ "$count" -eq 0 ]; then note "No crash report" "yes"; else note "No crash report" "NO"; fi
}

look_for_errors() {
  local errors
  echo "==> Errors in Hueline's own log"
  # The first line of "log show" is a header. "messageType IN {...}" is accepted
  # there too, but finds nothing.
  if ! errors="$(log show --start "$START" --style compact \
    --predicate "subsystem == \"$BUNDLE_ID\" AND (messageType == error OR messageType == fault)" 2>/dev/null)"; then
    note "No errors in Hueline's log" "not tried"
    return
  fi
  errors="$(tail -n +2 <<<"$errors")"
  if [ -z "$errors" ]; then
    note "No errors in Hueline's log" "yes"
  else
    head -n 20 <<<"$errors"
    note "No errors in Hueline's log" "NO"
  fi

  # Only for reading: macOS's own frameworks report many harmless errors.
  echo "==> Errors of macOS's frameworks in the Hueline process (the last 20, not counted)"
  log show --start "$START" --style compact \
    --predicate "process == \"Hueline\" AND (messageType == error OR messageType == fault)" 2>/dev/null \
    | tail -n +2 | tail -n 20 | cut -c 1-300 || true
}

SYSTEM="macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion)), $(uname -m)"
echo "==> $SYSTEM"
first_start
second_start
look_for_crashes
look_for_errors

RESULT="passed"
if [ "$FAILED" -ne 0 ]; then RESULT="FAILED"; fi
echo "==> $SYSTEM: $RESULT"
cat >> "${GITHUB_STEP_SUMMARY:-/dev/null}" <<EOF
### $SYSTEM: $RESULT

| Check | Result |
|---|---|
$ROWS
This checks that Hueline opens and does not crash, not how it looks.
EOF
exit "$FAILED"
