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
stop_recording() {
  local pid="$REC" status=0 deadline
  kill -INT "$pid" 2>/dev/null || true
  deadline=$((SECONDS + 15))
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Recorder did not stop after SIGINT; sending SIGTERM." >&2
      status=1
      kill -TERM "$pid" 2>/dev/null || true
      break
    fi
    sleep 0.2
  done
  deadline=$((SECONDS + 5))
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Recorder did not stop after SIGTERM; sending SIGKILL." >&2
      status=1
      kill -KILL "$pid" 2>/dev/null || true
      break
    fi
    sleep 0.2
  done
  wait "$pid" || status=1
  REC=""
  return "$status"
}
collect_recording_diagnostics() {
  echo "Collecting recorder startup diagnostics (15s per command)." >&2
  python3 - "$OUT" "$UDID" "$REC" > "$OUT/recorder-diagnostics.log" 2>&1 <<'PY'
import pathlib
import subprocess
import sys

out = pathlib.Path(sys.argv[1])
udid, recorder = sys.argv[2:]

def collect(name, command):
    with (out / name).open("w") as log:
        try:
            result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=15)
            print(name, "exit", result.returncode, flush=True)
        except (OSError, subprocess.TimeoutExpired) as error:
            print(name, str(error), flush=True)

collect("recorder-sample.log", ["sample", recorder, "1", "10", "-file", str(out / "recorder.sample.txt")])
collect("memory.log", ["vm_stat"])
collect("processes.log", ["ps", "-axo", "pid,ppid,%cpu,rss,command"])
for line in (out / "processes.log").read_text().splitlines()[1:]:
    fields = line.split(None, 4)
    if len(fields) != 5:
        continue
    pid, _, _, _, command = fields
    if command.endswith("/com.apple.CoreSimulator.CoreSimulatorService") or (command.startswith("launchd_sim ") and f"/{udid}/" in command):
        collect(f"process-{pid}-sample.log", ["sample", pid, "1", "10", "-file", str(out / f"process-{pid}.sample.txt")])
collect("devices.json", ["xcrun", "simctl", "list", "devices", "booted", "--json"])
collect("desktop.log", ["screencapture", "-x", str(out / "desktop.png")])
collect("device-screenshot.log", ["xcrun", "simctl", "io", udid, "screenshot", "--type=png", str(out / "device.png")])
PY
}
cleanup() {
  local exit_status=$?
  if [ -n "$REC" ]; then
    stop_recording || true
  fi
  if [ "$exit_status" -ne 0 ] && [ -f "$OUT/settings-interaction.log" ]; then
    cat "$OUT/settings-interaction.log" >&2 || true
  fi
  rm -rf "$STAGE"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

TEST_LOGS="${UI_TEST_LOGS:-bazel-testlogs/Tests/LocalSettingsHarness/LocalSettingsUITests}"
if [[ "$TEST_LOGS" == "direct-launch" ]]; then
cat > "$OUT/expected-visual-invariants.log" <<'EOF'
Full Direct app, with no App Group or extensions, on a fresh simulator. Both the light cold launch and dark relaunch must leave the launch screen for the Telegram welcome page with a visible, unobstructed Start Messaging button. No stuck blank window, storage alert, or crash. A deliberate private storage failure on the final launch must show an actionable storage error instead of a blank screen.
EOF
elif [[ "$TEST_LOGS" == "bazel-testlogs/Tests/ChatLifecycleHarness/ChatLifecycleUITests" ]]; then
cat > "$OUT/expected-visual-invariants.log" <<'EOF'
Evidence scope: production nativeWindowHostView -> Window1 -> NavigationController -> real composer/editor. The small screen consumes ContainerViewLayout, never keyboard notifications or an independently written keyboard height. Isolated offline Account/Postbox, production enqueue, send coordinator and draft codec; not full authenticated ChatControllerNode, a photo/voice picker, iOS15 runtime, or physical-device proof.
Keyboard: on each of three focus/type/dismiss cycles the composer must lift above the real software keyboard, settle without overlap, and return within 2pt of resting Y when hidden. The formerly covered Page action must receive a touch. Examine all moving frames for clipping, separation, and a panel lagging or snapping independently; do not infer animation quality from settled assertions.
Sending: the production send button enqueues a ScheduledLocal message without a server acknowledgement. The accepted draft clears, persisted input is empty, and the native scheduled-messages accessory appears. A new draft after navigation back remains intact; no late action may clear it.
Navigation: leave while the keyboard is visible, destination must have no keyboard/phantom inset; return, refocus and type again. Both legacy and engine backends. Navigation and keyboard should settle in their native transition duration; no persistent occlusion or duplicate content.
Recording: simctl variable-rate real-time video, not resampled. LOCAL_SETTINGS_CAPTURE screenshot names/epoch timestamps identify each phase. Use ffprobe presentation timestamps and labelled frames to assess motion.
EOF
else
cat > "$OUT/expected-visual-invariants.log" <<'EOF'
Evidence scope: loginless fixture data rendered by the exact production Privacy & Security entries/item builders, then the production Local Privacy controller with production account-local storage in an isolated harness bundle. This is not an authenticated account test; native peer selection/account-backed destinations are not exercised. Local labels use built-in EN/ZH translations; upstream parent labels use the bundled English fallback.
Before scrolling: Local Privacy is the first content row above Blocked Users, with and without optional passkeys/login-email/session rows; no duplicate old entry.
Opening and closing: native horizontal push/pop moves the list and navigation coherently, with no clipped, duplicated, flashing, or detached rows at any frame; it should settle smoothly in the native transition duration (roughly 0.3–0.5 seconds).
Child: Six independent privacy switches are visible: suppress online, force offline, hide read receipts, hide typing, hide story views, and delay sends. Each native control changes immediately without changing its neighbours; explanations fit and do not promise absolute invisibility. On and Off survive process relaunch, while a separate account stays Off. Light/dark and English/Chinese labels fit.
LocalControlsUITests: on the live tab bar, four taps stay put; five or a longer burst opens one Local Privacy controller. A single Back restores Chats. A real Send menu anchored to a fixture button adds Send Now only when delayed sends are enabled; other actions remain visible, aligned and usable. It should open/close once without duplicated rows or clipping. The callback is not a server acknowledgement.
The same header must lose and regain its story avatars with one centered title; no old view, duplicate title or residual expanded gap. Profile rating closes up to the last-seen label when hidden. Mutual-contact arrows belong at the right of the correct rows only, clear of long names and selection controls, and disappear and reappear on the same recycled row. Check light/dark and English/Chinese. The account, sample data, tabs' contents, scroll states and action readouts are offline fixtures, not a signed-in client.
Member-presence target: production basic-group pane/search and profile-header item show recently -> online -> recently -> online together, without reopening, moving bounds, clipped text, duplicate rows or flashes. Both native and selected approximation, light/dark. Fixture data and real Postbox; not an authenticated supergroup or complete profile screen.
Keyboard target: production legacy/native panel and editors show the real software keyboard while typing. After dismissal the keyboard stays absent beyond 300ms, composer returns within 2pt of resting Y, and the formerly covered Page action receives touches. Three cycles plus leave/return/refocus; keyboard and composer should move smoothly together without a persistent gap. Harness layout is not the full ChatControllerNode inset driver.
Recording: simctl variable-rate real-time video, not resampled. Screenshot names and epoch timestamps are in runner.log for selecting navigation/toggle ranges with tools/animation_sheet.py.
EOF
fi
cat "$OUT/expected-visual-invariants.log"
# Cold hosted runners have taken about 200s to initialize recording after compilation.
READY_TIMEOUT=300
echo "Starting simulator recording (${READY_TIMEOUT}s readiness limit)."
date -u '+Recording requested at %Y-%m-%dT%H:%M:%SZ' > "$OUT/settings-interaction.log"
python3 -c 'import time; print("record_request_epoch=" + str(time.time()))' >> "$OUT/settings-interaction.log"
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/settings-interaction.mp4" >> "$OUT/settings-interaction.log" 2>&1 &
REC=$!
READY_DEADLINE=$((SECONDS + READY_TIMEOUT))
while ! grep -q 'Recording started' "$OUT/settings-interaction.log"; do
  if ! kill -0 "$REC" 2>/dev/null; then
    echo "Recorder exited before becoming ready." >&2
    collect_recording_diagnostics || true
    exit 1
  fi
  if [ "$SECONDS" -ge "$READY_DEADLINE" ]; then
    echo "Recorder startup timed out after ${READY_TIMEOUT}s." >&2
    collect_recording_diagnostics || true
    exit 1
  fi
  sleep 0.2
done
python3 -c 'import time; print("record_ready_epoch=" + str(time.time()))' >> "$OUT/settings-interaction.log"
echo "Recording ready; starting the native UI test."

set +e
"$@" 2>&1 | tee "$OUT/ui-test.log"
STATUS=${PIPESTATUS[0]}
set -e
echo "Native UI test exited with status $STATUS; stopping recording."
if ! kill -0 "$REC" 2>/dev/null; then
  echo "The recorder exited before the native UI test ended; the video is incomplete." >&2
  if [ "$STATUS" -eq 0 ]; then STATUS=1; fi
fi
if ! stop_recording; then
  if [ "$STATUS" -eq 0 ]; then STATUS=1; fi
fi
if [[ "$TEST_LOGS" == "direct-launch" ]]; then
  # simctl launches the actual app; screenshots are captured directly, not via XCTest.
  exit "$STATUS"
fi
echo "Recording stopped; exporting native test evidence."

# Bazel places the runner's xcresult in undeclared outputs, either loose or in outputs.zip.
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
if [ "$STATUS" -ne 0 ]; then
  # Optional unified-log collection must not prevent the xcresult and screenshots from being retained.
  echo "Collecting native touch logs (30s limit)."
  python3 -c 'import subprocess, sys; subprocess.run(sys.argv[1:], check=True, timeout=30)' \
    xcrun simctl spawn "$UDID" log show --last 15m --style compact \
    --predicate 'eventMessage BEGINSWITH "LOCAL_SETTINGS_TOUCH"' > "$OUT/touch-events.log" 2>&1 || true
fi
exit "$STATUS"
