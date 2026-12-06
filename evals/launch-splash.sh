#!/bin/bash
# Fresh install of the Release build, launch while recording the simulator screen, then
# measure from the video: splash time = first frame that differs from the home screen
# (the tap / launch zoom) until the first frame after which the screen no longer changes.
. "$(dirname "$0")/lib.sh"
need_app "$RELEASE_APP"
UDID=$(udid_for "$IPHONE_NAME") || { reason "simulator '$IPHONE_NAME' not found"; exit 2; }
boot "$UDID"
fresh_install "$UDID" "$RELEASE_APP" || { reason "install failed"; exit 2; }
# Appearance changes animate the wallpaper; do it before recording and let it finish.
xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1 || true
xcrun simctl terminate "$UDID" com.apple.Preferences >/dev/null 2>&1 || true
sleep 3
start=$(date +%s)
VIDEO="$CHECK_DIR/launch.mp4"; rm -f "$VIDEO"
xcrun simctl io "$UDID" recordVideo --codec h264 --force "$VIDEO" > "$CHECK_DIR/record.log" 2>&1 &
REC=$!
for _ in $(seq 50); do grep -q "Recording started" "$CHECK_DIR/record.log" && break; sleep 0.1; done
sleep 1
# Tutorial marked as seen so the app lands on its home screen; the splash is NOT skipped.
xcrun simctl launch "$UDID" "$BUNDLE_ID" -tutorial.seen YES
sleep 6
pid=$(app_pid "$UDID")
kill -INT $REC; wait $REC 2>/dev/null
echo "EVIDENCE: ${VIDEO#$ROOT/}"
[ -n "$pid" ] && echo "METRIC alive_after_6s=1" || echo "METRIC alive_after_6s=0"
crashes=$(crashes_since "$start" | wc -l | tr -d ' ')
echo "METRIC crash_reports=$crashes"
python3 "$(dirname "$0")/measure_settle.py" "$VIDEO" "$CHECK_DIR" || { reason "could not measure the video"; exit 2; }
xcrun simctl screenshot "$UDID" "$CHECK_DIR/after-launch.png" >/dev/null 2>&1 \
  || xcrun simctl io "$UDID" screenshot "$CHECK_DIR/after-launch.png" >/dev/null 2>&1
echo "EVIDENCE: ${CHECK_DIR#$ROOT/}/after-launch.png"
[ -n "$pid" ] || { reason "the app was not running 6 s after launch"; exit 1; }
reason "app running 6 s after a fresh launch; splash time measured from the screen recording"
