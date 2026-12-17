#!/bin/bash
# Multi-screen screenshots for ClearPulse on iPhone simulator (light, airy theme + demo dataset).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/screenshots"
mkdir -p "$OUT"
cp "$ROOT/ClearPulse/Assets.xcassets/AppIcon.appiconset/AppIcon.png" "$OUT/AppIcon.png"

APP="$(find "$ROOT/build/DerivedData" -path '*Debug-iphonesimulator/ClearPulse.app' -type d | head -n 1)"
if [[ -z "$APP" ]]; then
  echo "Debug iOS app was not built." >&2
  exit 1
fi

python3 - <<'PY' > "$OUT/devices.txt"
import json, subprocess
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
phones = []
for runtime, devices in data["devices"].items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        if device.get("isAvailable") and "iPhone" in device.get("name", ""):
            phones.append(device)

def pick(predicate):
    for device in phones:
        if predicate(device["name"]):
            return device
    return None

regular = (
    pick(lambda name: name in {"iPhone 17", "iPhone 16"})
    or pick(lambda name: "Pro" in name and "Max" not in name)
    or (phones[0] if phones else None)
)
if regular is None:
    raise SystemExit("No iPhone simulator is available")
print(regular["udid"])
print(regular["name"].replace(" ", "-"))
PY

PICKED=()
while IFS= read -r line; do
  PICKED+=("$line")
done < "$OUT/devices.txt"

UDID="${PICKED[0]}"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$APP"

capture_screen() {
  local outfile="$1"
  shift
  xcrun simctl terminate "$UDID" com.rookiei1.clearpulse || true
  xcrun simctl launch "$UDID" com.rookiei1.clearpulse -ClearPulseInMemory -ClearPulseDemo "$@"
  sleep 3
  xcrun simctl io "$UDID" screenshot "$OUT/$outfile"
}

capture_screen "01-today.png" -ClearPulseTab today
capture_screen "02-records-workouts.png" -ClearPulseTab records -ClearPulseRecordsSegment workouts
capture_screen "03-records-sleep.png" -ClearPulseTab records -ClearPulseRecordsSegment sleep
capture_screen "04-navigation.png" -ClearPulseTab navigation -ClearPulseDemoNav
capture_screen "05-analytics.png" -ClearPulseTab analytics
capture_screen "06-guided-active.png" -ClearPulseTab today -ClearPulseOpenGuided -ClearPulseGuidedActive
capture_screen "07-watch-locator.png" -ClearPulseTab watch -ClearPulseWatchSegment locator
capture_screen "08-watch-pet.png" -ClearPulseTab watch -ClearPulseWatchSegment pet
capture_screen "09-watch-alarm.png" -ClearPulseTab watch -ClearPulseWatchSegment alarm

find "$OUT" -name '*.png' -print
