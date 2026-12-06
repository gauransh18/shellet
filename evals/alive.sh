#!/bin/bash
# Usage: alive.sh <since-epoch>. Is the app still running, and any crash report since then?
. "$(dirname "$0")/lib.sh"
UDID=$(udid_for "$IPHONE_NAME")
pid=$(app_pid "$UDID")
reports=$(crashes_since "$1")
echo "running=$([ -n "$pid" ] && echo yes || echo no) crash_reports=$(printf '%s' "$reports" | grep -c . )"
[ -n "$reports" ] && echo "$reports"
true
