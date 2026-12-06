#!/bin/bash
# Clean Release build for the simulator. Counts warnings from our own sources only
# (Racklight/, RacklightTool/, scripts/); warnings inside Swift packages are not ours to fix.
. "$(dirname "$0")/lib.sh"
LOG="$CHECK_DIR/xcodebuild.log"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RELEASE_DD" \
  -clonedSourcePackagesDirPath "$SPM_DIR" CODE_SIGNING_ALLOWED=NO \
  clean build > "$LOG" 2>&1
code=$?
echo "EVIDENCE: ${LOG#$ROOT/}"
grep -E "^($ROOT/)?(Racklight|RacklightTool|scripts)/[^:]+:[0-9]+(:[0-9]+)?: warning:" "$LOG" \
  | sed "s|^$ROOT/||" | sort -u > "$CHECK_DIR/own-warnings.txt"
own=$(wc -l < "$CHECK_DIR/own-warnings.txt" | tr -d ' ')
all=$(grep -c ": warning:" "$LOG")
echo "METRIC own_warnings=$own"
echo "METRIC all_warnings=$all"
[ "$own" -gt 0 ] && { echo "Own warnings:"; cat "$CHECK_DIR/own-warnings.txt"; }
if [ $code -ne 0 ]; then
  reason "Release build failed: $(grep -m1 -E 'error:' "$LOG" | sed "s|$ROOT/||" | cut -c1-160)"
  exit 1
fi
reason "Release build succeeded; $own warning(s) in our own sources, $((all - own)) from packages or tools (ignored)"
[ "$own" -eq 0 ]
