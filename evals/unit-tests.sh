#!/bin/bash
# Runs every test target in the scheme. Passing needs at least one test to run.
. "$(dirname "$0")/lib.sh"
targets=$(xcodebuild -project "$PROJECT" -list -json 2>/dev/null | python3 -c '
import json, sys
print("\n".join(t for t in json.load(sys.stdin)["project"]["targets"] if "test" in t.lower()))')
echo "Test targets: ${targets:-none}"
if [ -z "$targets" ]; then
  echo "METRIC tests_run=0"
  reason "the project has no test target, so no tests ran"
  exit 1
fi
UDID=$(udid_for "$IPHONE_NAME") || { reason "simulator '$IPHONE_NAME' not found"; exit 2; }
RESULT="$CHECK_DIR/tests.xcresult"; rm -rf "$RESULT"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -destination "id=$UDID" \
  -derivedDataPath "$ROOT/build/eval-test" -clonedSourcePackagesDirPath "$SPM_DIR" \
  -resultBundlePath "$RESULT" test > "$CHECK_DIR/xcodebuild.log" 2>&1
code=$?
xcrun xcresulttool get test-results summary --path "$RESULT" --format json > "$CHECK_DIR/summary.json" 2>/dev/null
python3 - "$CHECK_DIR/summary.json" <<'PY'
import json, sys
try:
    s = json.load(open(sys.argv[1]))
except Exception:
    s = {}
print(f"METRIC tests_run={s.get('totalTestCount', 0)}")
print(f"METRIC tests_failed={s.get('failedTests', 0)}")
PY
[ $code -eq 0 ] && reason "xcodebuild test succeeded" || reason "xcodebuild test failed (exit $code)"
exit $code
