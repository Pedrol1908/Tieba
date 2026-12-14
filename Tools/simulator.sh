#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcrun simctl list devices available -j >build/devices.json
device=$(python3 - <<'PY'
import json,re
candidates=[]
for key, devices in json.load(open('build/devices.json'))['devices'].items():
    m=re.search(r'iOS-(\d+)-(\d+)', key)
    if not m or int(m[1])<27: continue
    for d in devices:
        if d['name'].startswith('iPhone'):
            candidates.append((d['name']!='iPhone 17',-int(m[2]), d['name'],d['udid']))
if not candidates: raise SystemExit("No iOS 27 simulator")
print(min(candidates)[-1])
PY
)
app=build/sim/Build/Products/Debug-iphonesimulator/Tieba.app
id=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
if [[ $1 == boot ]]; then
  echo "Booting $device"
  xcrun simctl boot "$device"
  xcrun simctl bootstatus "$device"
  exit 0
fi
if [[ $1 == install ]]; then
  xcrun simctl install "$device" "$app"
  exit 0
fi
if [[ $1 == interactions ]]; then
  status=0
  xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/sim \
    -parallel-testing-enabled NO -resultBundlePath build/Navigation.xcresult \
    -only-testing:TiebaUITests -quiet test || status=$?
  xcrun xcresulttool get test-results summary --path build/Navigation.xcresult | tee build/interactions.json
  if [[ $status != 0 ]]; then exit "$status"; fi
  python3 - <<'PY'
import json
r=json.load(open('build/interactions.json'))
assert r['passedTests'] >= 11 and r['failedTests'] == 0 and r['skippedTests'] == 0
PY
  exit 0
fi
prefix=""
if [[ "$1" == tablet ]]; then
  phone="$device"
  device=$(python3 - <<'PY'
import json,re
devices=json.load(open('build/devices.json'))['devices']
choices=[]
for key,items in devices.items():
    m=re.search(r'iOS-(\d+)-(\d+)',key)
    if not m or int(m[1])<27: continue
    for d in items:
        if d['name'].startswith('iPad'):
            choices.append((-int(m[1]),-int(m[2]),'11-inch' not in d['name'],d['name'],d['udid']))
if not choices: raise SystemExit("No iPad simulator with iOS 27+")
print(min(choices)[-1])
PY
)
  xcrun simctl shutdown "$phone" || true
  echo "Booting iPad $device"
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" "$app"
  prefix="ipad-"
  screens=(home thread crop preview)
else
  screens=(home forum thread nested lookup settings theme crop icons palette emotes search gallery preview)
fi
xcrun swiftc Tools/ScreenCheck.swift -o build/check-screen
launch="build/${prefix}launch.txt"
process="build/${prefix}process.txt"
> "$launch"
> "$process"
for screen in "${screens[@]}"; do
  if [[ "$screen" == forum || ( "$screen" == thread && "$1" == tablet ) ]]; then xcrun simctl ui "$device" appearance dark; fi
  if [[ "$screen" == lookup || "$screen" == preview ]]; then xcrun simctl ui "$device" appearance light; fi
  SIMCTL_CHILD_TIEBA_PREVIEW="$screen" xcrun simctl launch --terminate-running-process "$device" "$id" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN | tee -a "$launch"
  case "$screen" in
    lookup|settings|theme|crop|icons|palette|emotes) sleep 9 ;;
    nested|search|gallery) sleep 23 ;;
    preview) sleep 32 ;;
    *) sleep 15 ;;
  esac
  for attempt in 1 2 3 4; do
    xcrun simctl io "$device" screenshot "build/$prefix$screen.png"
    if build/check-screen "build/$prefix$screen.png"; then break; fi
    if [[ "$attempt" == 4 ]]; then
      echo "Blank simulator screen: $screen" >&2
      exit 1
    fi
    sleep 8
  done
  pid=$(awk -F': ' '/io.github.pedrol1908.tieba/ {print $2}' "$launch" | tail -1)
  ps -p "$pid" -o pid=,comm= | tee -a "$process"
done
test "$(grep -c 'Tieba' "$process")" -eq "${#screens[@]}"
