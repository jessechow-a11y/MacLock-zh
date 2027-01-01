#!/bin/sh
# Prove selected-app blocking continues after the UI process is gone, and stops on time.
set -eu

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
app_dir="$project_dir/.build/MacLock.app"
guardian="$app_dir/Contents/Library/Helpers/MacLockGuardian"
helper="$app_dir/Contents/Library/Helpers/MacLockProtectionHelper"
work=$(mktemp -d "${TMPDIR:-/tmp}/maclock-block-test.XXXXXX")
state="$work/app-block.json"
dummy_id="com.maclock.zh.blocktest"
dummy_app="$work/BlockTest.app"
guardian_pid=""
helper_pid=""
dummy_pid=""

cleanup() {
  if [ -n "$dummy_pid" ]; then kill "$dummy_pid" >/dev/null 2>&1 || true; fi
  if [ -n "$guardian_pid" ]; then kill "$guardian_pid" >/dev/null 2>&1 || true; fi
  if [ -n "$helper_pid" ]; then kill "$helper_pid" >/dev/null 2>&1 || true; fi
  pkill -f "$dummy_app/Contents/MacOS/BlockTest" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT HUP INT TERM

if [ ! -x "$guardian" ] || [ ! -x "$helper" ]; then
  "$project_dir/scripts/build-app.sh" >/dev/null
fi

mkdir -p "$dummy_app/Contents/MacOS"
cat > "$dummy_app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>$dummy_id</string>
  <key>CFBundleName</key>
  <string>BlockTest</string>
  <key>CFBundleExecutable</key>
  <string>BlockTest</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
</dict>
</plist>
EOF
# A real Mach-O binary is required. A shell script would show up as /bin/sh,
# which is not inside the .app wrapper and would not match the bundle identifier.
cat > "$work/BlockTest.c" <<'EOF'
#include <unistd.h>
int main(void) {
  for (;;) pause();
}
EOF
cc -o "$dummy_app/Contents/MacOS/BlockTest" "$work/BlockTest.c"

start_dummy() {
  "$dummy_app/Contents/MacOS/BlockTest" >/dev/null 2>&1 &
  dummy_pid=$!
}

dummy_running() {
  if [ -n "$dummy_pid" ] && kill -0 "$dummy_pid" >/dev/null 2>&1; then
    return 0
  fi
  pgrep -f "$dummy_app/Contents/MacOS/BlockTest" >/dev/null 2>&1
}

wait_until_dummy_stops() {
  i=0
  while [ "$i" -lt 20 ]; do
    if ! dummy_running; then
      dummy_pid=""
      return 0
    fi
    i=$((i + 1))
    sleep 0.25
  done
  echo "Blocked dummy app was still running." >&2
  echo "state file:" >&2
  cat "$state" >&2 || true
  if [ -n "$guardian_pid" ]; then
    echo "guardian pid $guardian_pid running? $(kill -0 "$guardian_pid" >/dev/null 2>&1 && echo yes || echo no)" >&2
  fi
  if [ -n "$helper_pid" ]; then
    echo "helper pid $helper_pid running? $(kill -0 "$helper_pid" >/dev/null 2>&1 && echo yes || echo no)" >&2
  fi
  ps -axo pid,command | grep -F "$dummy_app/Contents/MacOS/BlockTest" | grep -v grep >&2 || true
  return 1
}

write_state() {
  deadline_epoch=$1
  python3 - "$state" "$deadline_epoch" "$dummy_id" <<'PY'
import json, sys, datetime
path, deadline, bundle_id = sys.argv[1], int(sys.argv[2]), sys.argv[3]
payload = {
    "deadline": datetime.datetime.fromtimestamp(deadline, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "bundleIDs": [bundle_id],
    "updatedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}
with open(path, "w", encoding="utf-8") as handle:
    json.dump(payload, handle)
PY
}

export MACLOCK_APP_BLOCK_STATE="$state"

# The UI process is intentionally not started. This matches Quit, Force Quit, and kill.
deadline=$(( $(date +%s) + 8 ))
write_state "$deadline"
start_dummy
sleep 0.3
if ! dummy_running; then
  echo "Dummy app failed to start." >&2
  exit 1
fi

"$guardian" >/dev/null 2>&1 &
guardian_pid=$!
wait_until_dummy_stops

# Guardian may relaunch the window. That must not erase the shared block snapshot.
sleep 1
python3 - "$state" "$dummy_id" <<'PY'
import json, sys
state = json.load(open(sys.argv[1], encoding="utf-8"))
if sys.argv[2] not in state.get("bundleIDs", []) or not state.get("deadline"):
    raise SystemExit("Relaunching MacLock cleared the active app-block snapshot.")
PY

# Reopening the blocked app while the UI is still gone must fail until the deadline.
start_dummy
wait_until_dummy_stops

# After the deadline, the same app must be allowed to stay open.
now=$(date +%s)
if [ "$now" -lt "$deadline" ]; then
  sleep $((deadline - now + 1))
fi
start_dummy
sleep 2
if ! dummy_running; then
  echo "Dummy app did not stay open after the block ended." >&2
  exit 1
fi
kill "$dummy_pid" >/dev/null 2>&1 || true
dummy_pid=""
kill "$guardian_pid" >/dev/null 2>&1 || true
guardian_pid=""

# Repeat with the protection helper, which is the process that also survives reboot.
deadline=$(( $(date +%s) + 8 ))
write_state "$deadline"
start_dummy
sleep 0.3
"$helper" >/dev/null 2>&1 &
helper_pid=$!
wait_until_dummy_stops
now=$(date +%s)
if [ "$now" -lt "$deadline" ]; then
  sleep $((deadline - now + 1))
fi
start_dummy
sleep 2
if ! dummy_running; then
  echo "Protection helper kept blocking after the deadline." >&2
  exit 1
fi

echo "Selected-app blocking survived without the UI and ended on time."
