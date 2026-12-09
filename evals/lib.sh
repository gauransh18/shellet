#!/bin/bash
# Shared helpers for Shellet's /eval checks. Sourced, not run.
set -uo pipefail

ROOT="${EVAL_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"
BUNDLE_ID="app.racklight.spike"
SCHEME="Racklight"
PROJECT="Racklight.xcodeproj"
# Package checkouts are shared between builds so a clean build doesn't re-clone them.
SPM_DIR="$ROOT/build/SPM"
RELEASE_DD="$ROOT/build/eval-release"
DEBUG_DD="$ROOT/build/eval-debug"
RELEASE_APP="$RELEASE_DD/Build/Products/Release-iphonesimulator/Racklight.app"
DEBUG_APP="$DEBUG_DD/Build/Products/Debug-iphonesimulator/Racklight.app"
IPHONE_NAME="${SHELLET_EVAL_IPHONE:-iPhone 17 Pro}"
IPAD_NAME="${SHELLET_EVAL_IPAD:-iPad Pro 11-inch (M5)}"
CHECK_DIR="${EVAL_CHECK_DIR:-$ROOT/build/eval-scratch}"
mkdir -p "$CHECK_DIR"

# Local, gitignored settings (test VNC target and so on). Never echoed.
[ -f "$ROOT/evals.local.env" ] && { set -a; . "$ROOT/evals.local.env"; set +a; }
# Fallback test target: the Linux VNC spike server from spike.local.env (see PLAN.md).
# It is not a Mac, so checks that need a Mac treat it as missing.
if [ -z "${SHELLET_EVAL_VNC_HOST:-}" ] && [ -f "$ROOT/spike.local.env" ]; then
  SHELLET_EVAL_VNC_HOST=$(. "$ROOT/spike.local.env"; echo "${VNC_HOST:-}")
  SHELLET_EVAL_VNC_PORT=$(. "$ROOT/spike.local.env"; echo "${VNC_PORT:-5900}")
  SHELLET_EVAL_VNC_KIND=linux
  export SHELLET_EVAL_VNC_HOST SHELLET_EVAL_VNC_PORT SHELLET_EVAL_VNC_KIND
fi
RELAY_PORT="${SHELLET_EVAL_RELAY_PORT:-15901}"

reason() { echo "REASON: $*"; }

# UDID of an available simulator by exact name.
udid_for() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for d in devices:
        if d["name"] == name and d.get("isAvailable", True):
            print(d["udid"]); sys.exit(0)
sys.exit(1)' "$1"
}

boot() {
  local udid="$1"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
}

# Fresh install: removes the app and all its data first.
fresh_install() {
  local udid="$1" app="$2"
  xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl uninstall "$udid" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl install "$udid" "$app"
}

app_pid() {
  xcrun simctl spawn "$1" launchctl list 2>/dev/null | awk -v id="$BUNDLE_ID" '$3 ~ "UIKitApplication:" id {print $1; exit}'
}

# Crash reports for the app written since an epoch time.
crashes_since() {
  local since="$1"
  python3 - "$since" <<'PY'
import glob, os, sys
since = float(sys.argv[1])
base = os.path.expanduser("~/Library/Logs/DiagnosticReports")
for pattern in ("Racklight*.ips", "Racklight*.crash", "Shellet*.ips", "*/Racklight*.ips"):
    for path in glob.glob(os.path.join(base, pattern)):
        if os.path.getmtime(path) >= since:
            print(path)
PY
}

need_app() {
  [ -d "$1" ] || { reason "no built app at ${1#$ROOT/}; the build check did not produce one"; exit 2; }
}
