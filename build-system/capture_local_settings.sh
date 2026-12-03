#!/bin/bash
set -euo pipefail

if [ "$#" -lt 4 ] || [ "$3" != "--" ]; then
  echo "Usage: bash build-system/capture_local_settings.sh OUTPUT_DIR SIMULATOR_UDID -- TEST_COMMAND [ARG ...]" >&2
  exit 2
fi
OUT="$1"
UDID="$2"
shift 3
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
STAGE=$(mktemp -d)
REC=""
cleanup() {
  if [ -n "$REC" ]; then
    kill -INT "$REC" 2>/dev/null || true
    wait "$REC" || true
  fi
  rm -rf "$STAGE"
}
trap cleanup EXIT

cat > "$OUT/expected-visual-invariants.log" <<'EOF'
Evidence scope: loginless fixture data rendered by the exact production Privacy & Security entries/item builders, then the production Local Privacy controller with production account-local storage in an isolated harness bundle. This is not an authenticated account test; native peer selection/account-backed destinations are not exercised. Local labels use built-in EN/ZH translations; upstream parent labels use the bundled English fallback.
Before scrolling: Local Privacy is the first content row above Blocked Users, with and without optional passkeys/login-email/session rows; no duplicate old entry.
Opening and closing: native horizontal push/pop moves the list and navigation coherently, with no clipped, duplicated, flashing, or detached rows at any frame; it should settle smoothly in the native transition duration (roughly 0.3–0.5 seconds).
Child: Ghost Mode is the first visible switch. Its native trailing control changes immediately; the explanation fits and does not promise absolute invisibility. On and Off survive process relaunch, while a separate account stays Off. Light/dark and English/Chinese labels fit.
Recording: simctl variable-rate real-time video, not resampled. Screenshot names and epoch timestamps are in runner.log for selecting navigation/toggle ranges with tools/animation_sheet.py.
EOF
cat "$OUT/expected-visual-invariants.log"
date -u '+Recording requested at %Y-%m-%dT%H:%M:%SZ' > "$OUT/settings-interaction.log"
python3 -c 'import time; print("record_request_epoch=" + str(time.time()))' >> "$OUT/settings-interaction.log"
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/settings-interaction.mp4" >> "$OUT/settings-interaction.log" 2>&1 &
REC=$!
for ATTEMPT in {1..100}; do
  if grep -q 'Recording started' "$OUT/settings-interaction.log"; then break; fi
  sleep 0.1
done
grep -q 'Recording started' "$OUT/settings-interaction.log"
python3 -c 'import time; print("record_ready_epoch=" + str(time.time()))' >> "$OUT/settings-interaction.log"

set +e
"$@" 2>&1 | tee "$OUT/ui-test.log"
STATUS=${PIPESTATUS[0]}
set -e
kill -INT "$REC"
wait "$REC"
REC=""

if [ "$STATUS" -ne 0 ]; then
  xcrun simctl spawn "$UDID" log show --last 15m --style compact \
    --predicate 'eventMessage BEGINSWITH "LOCAL_SETTINGS_TOUCH"' > "$OUT/touch-events.log" 2>&1 || true
fi

# Bazel places the runner's xcresult in undeclared outputs, either loose or in outputs.zip.
TEST_LOGS="bazel-testlogs/Tests/LocalSettingsHarness/LocalSettingsUITests"
if [ -f "$TEST_LOGS/test.log" ]; then
  # Make.py uses --test_output=errors; retain successful XCTest output without rerunning it.
  cp "$TEST_LOGS/test.log" "$OUT/runner.log"
fi
RESULT_ROOT="$TEST_LOGS"
if [ -f "$TEST_LOGS/test.outputs/outputs.zip" ]; then
  unzip -q "$TEST_LOGS/test.outputs/outputs.zip" -d "$STAGE/outputs"
  RESULT_ROOT="$STAGE/outputs"
fi
if [ -d "$RESULT_ROOT" ]; then
  find -L "$RESULT_ROOT" -type d -name '*.xcresult' -prune > "$STAGE/results.list"
else
  touch "$STAGE/results.list"
fi
INDEX=0
IMAGE_COUNT=0
while IFS= read -r RESULT; do
  INDEX=$((INDEX + 1))
  # Bazel makes test outputs read-only; xcresulttool migrates the result database even on export.
  WRITABLE_RESULT="$STAGE/result-$INDEX.xcresult"
  if [ "$STATUS" -ne 0 ]; then WRITABLE_RESULT="$OUT/failed-$INDEX.xcresult"; fi
  cp -R "$RESULT" "$WRITABLE_RESULT"
  chmod -R u+w "$WRITABLE_RESULT"
  EXPORT="$OUT/attachments-$INDEX"
  if ! xcrun xcresulttool export attachments --path "$WRITABLE_RESULT" --output-path "$EXPORT" >> "$OUT/attachment-export.log" 2>&1; then
    if [ "$STATUS" -eq 0 ]; then STATUS=1; fi
    continue
  fi
  while IFS= read -r IMAGE; do
    IMAGE_COUNT=$((IMAGE_COUNT + 1))
  done < <(find "$EXPORT" -type f -name '*.png')
done < "$STAGE/results.list"
if [ "$IMAGE_COUNT" -eq 0 ]; then
  echo "No screenshot attachments exported from UI target xcresults; screenshot evidence is missing." | tee -a "$OUT/attachment-export.log" >&2
  if [ "$STATUS" -eq 0 ]; then STATUS=1; fi
fi
exit "$STATUS"
