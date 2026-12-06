#!/bin/bash
# Screenshots of the home screen in each of the six looks, on iPhone and iPad.
# Debug build, because demo mode (made-up computers, no real names) is Debug-only.
# Looks are set by launch argument; nothing on the device is changed.
. "$(dirname "$0")/lib.sh"
if [ ! -d "$DEBUG_APP" ] || [ -n "$(find Racklight RacklightTool project.yml -newer "$DEBUG_APP/Info.plist" -print -quit)" ]; then
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DEBUG_DD" \
    -clonedSourcePackagesDirPath "$SPM_DIR" CODE_SIGNING_ALLOWED=NO build > "$CHECK_DIR/debug-build.log" 2>&1 \
    || { reason "Debug build for screenshots failed"; exit 2; }
fi
SKINS="neon paper console modular pop hello"
shots=0
for device in "$IPHONE_NAME" "$IPAD_NAME"; do
  UDID=$(udid_for "$device") || { reason "simulator '$device' not found"; exit 2; }
  boot "$UDID"
  xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1 || true
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 \
    --wifiBars 3 --cellularBars 4 >/dev/null 2>&1 || true
  fresh_install "$UDID" "$DEBUG_APP" || { reason "install failed on $device"; exit 2; }
  tag=$(echo "$device" | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')
  for skin in $SKINS; do
    xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null
    xcrun simctl launch "$UDID" "$BUNDLE_ID" -rlDemo YES -rlSkipSplash YES -tutorial.seen YES \
      -appearance.skin "$skin" >/dev/null || { reason "launch failed ($device, $skin)"; exit 2; }
    sleep 4
    out="$CHECK_DIR/$tag-$skin.png"
    xcrun simctl io "$UDID" screenshot "$out" >/dev/null 2>&1 || { reason "screenshot failed"; exit 2; }
    echo "EVIDENCE: ${out#$ROOT/}"
    shots=$((shots + 1))
  done
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null
  xcrun simctl status_bar "$UDID" clear >/dev/null 2>&1 || true
done
echo "METRIC screenshots=$shots"
reason "$shots home screen screenshots captured (6 looks x iPhone and iPad, demo data)"
