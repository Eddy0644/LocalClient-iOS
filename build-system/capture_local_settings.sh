#!/bin/bash
set -euo pipefail
OUT="$1"
mkdir -p "$OUT"
STAGE=$(mktemp -d)
UDID=$(xcrun simctl create LocalSettingsProof com.apple.CoreSimulator.SimDeviceType.iPhone-17 com.apple.CoreSimulator.SimRuntime.iOS-27-0)
REC=""
cleanup() {
  if [ -n "$REC" ]; then kill -INT "$REC" 2>/dev/null || true; wait "$REC" || true; fi
  xcrun simctl shutdown "$UDID" || true
  xcrun simctl delete "$UDID" || true
  rm -rf "$STAGE"
}
trap cleanup EXIT
unzip -q bazel-bin/Tests/LocalSettingsHarness/LocalSettingsHarness.ipa -d "$STAGE"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$STAGE/Payload/LocalSettingsHarness.app"
for LANGUAGE in en zh-Hans; do
  for THEME in light dark; do
    for PAGE in ghost privacy; do
      NAME="$PAGE-$LANGUAGE-$THEME"
      xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/$NAME.mp4" > "$OUT/$NAME.log" 2>&1 &
      REC=$!
      for ATTEMPT in {1..100}; do
        if grep -q 'Recording started' "$OUT/$NAME.log"; then break; fi
        sleep 0.1
      done
      grep -q 'Recording started' "$OUT/$NAME.log"
      xcrun simctl launch "$UDID" org.eddy0644.LocalSettingsHarness -language "$LANGUAGE" -theme "$THEME" -page "$PAGE"
      sleep 3
      xcrun simctl io "$UDID" screenshot "$OUT/$NAME.png"
      kill -INT "$REC"
      wait "$REC"
      REC=""
      xcrun simctl terminate "$UDID" org.eddy0644.LocalSettingsHarness
    done
  done
done
