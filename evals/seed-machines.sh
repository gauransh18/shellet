#!/bin/bash
# Installs the Release build fresh on the iPhone simulator and, with --seed, saves test
# computers into the app's data (machines.json). No Keychain, no real machines:
#   "Offline Mac"  192.0.2.1  (TEST-NET-1, never answers: the connect times out)
#   "Closed Port"  127.0.0.1:5999 (nothing listens: refused at once)
#   "Test VNC"     $SHELLET_EVAL_VNC_HOST:$SHELLET_EVAL_VNC_PORT, only if a test target is set
#   "Relay VNC"    127.0.0.1:$RELAY_PORT, the same target through tcp-relay.py
# Prints the simulator UDID. Launches the app on the home screen (no splash, no tutorial).
. "$(dirname "$0")/lib.sh"
need_app "$RELEASE_APP"
UDID=$(udid_for "$IPHONE_NAME") || { reason "simulator '$IPHONE_NAME' not found"; exit 2; }
boot "$UDID"
fresh_install "$UDID" "$RELEASE_APP" || { reason "install failed"; exit 2; }
if [ "${1:-}" = "--seed" ]; then
  DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" data)
  mkdir -p "$DATA/Library/Application Support"
  RELAY_PORT="$RELAY_PORT" python3 - "$DATA/Library/Application Support/machines.json" <<'PY'
import json, os, sys, uuid
machines = [
    {"id": str(uuid.uuid4()).upper(), "name": "Offline Mac", "host": "192.0.2.1", "port": 5900, "username": "", "kind": "mac"},
    {"id": str(uuid.uuid4()).upper(), "name": "Closed Port", "host": "127.0.0.1", "port": 5999, "username": "", "kind": "mac"},
]
host = os.environ.get("SHELLET_EVAL_VNC_HOST")
if host:
    machines.append({"id": str(uuid.uuid4()).upper(), "name": "Test VNC", "host": host,
                     "port": int(os.environ.get("SHELLET_EVAL_VNC_PORT", "5900")),
                     "username": os.environ.get("SHELLET_EVAL_VNC_USER", ""),
                     "kind": "mac" if os.environ.get("SHELLET_EVAL_VNC_KIND", "mac") == "mac" else "linux"})
    # The same server through tcp-relay.py, so a check can cut the line mid-session.
    machines.append({"id": str(uuid.uuid4()).upper(), "name": "Relay VNC", "host": "127.0.0.1",
                     "port": int(os.environ.get("RELAY_PORT", "15901")),
                     "username": os.environ.get("SHELLET_EVAL_VNC_USER", ""), "kind": machines[-1]["kind"]})
json.dump(machines, open(sys.argv[1], "w"))
print(f"seeded {len(machines)} computers")
PY
fi
xcrun simctl launch "$UDID" "$BUNDLE_ID" -rlSkipSplash YES -tutorial.seen YES >/dev/null
echo "UDID=$UDID"
echo "STARTED_EPOCH=$(date +%s)"
