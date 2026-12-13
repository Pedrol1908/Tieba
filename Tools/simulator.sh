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
  xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/sim \
    -parallel-testing-enabled NO -resultBundlePath build/Navigation.xcresult \
    -only-testing:TiebaUITests -quiet test
  xcrun xcresulttool get test-results summary --path build/Navigation.xcresult | tee build/interactions.json
  python3 - <<'PY'
import json
r=json.load(open('build/interactions.json'))
assert r['passedTests'] >= 3 and r['failedTests'] == 0 and r['skippedTests'] == 0
PY
  exit 0
fi
xcrun swiftc Tools/ScreenCheck.swift -o build/check-screen
screens=(home forum thread nested lookup settings theme icons palette emotes search gallery)
for screen in "${screens[@]}"; do
  if [[ "$screen" == forum ]]; then xcrun simctl ui "$device" appearance dark; fi
  if [[ "$screen" == lookup ]]; then xcrun simctl ui "$device" appearance light; fi
  SIMCTL_CHILD_TIEBA_PREVIEW="$screen" xcrun simctl launch --terminate-running-process "$device" "$id" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN | tee -a build/launch.txt
  case "$screen" in
    lookup|settings|theme|icons|palette|emotes) sleep 9 ;;
    nested|search|gallery) sleep 23 ;;
    *) sleep 15 ;;
  esac
  for attempt in 1 2 3 4; do
    xcrun simctl io "$device" screenshot "build/$screen.png"
    if build/check-screen "build/$screen.png"; then break; fi
    if [[ "$attempt" == 4 ]]; then
      echo "Blank simulator screen: $screen" >&2
      exit 1
    fi
    sleep 8
  done
  pid=$(awk -F': ' '/io.github.pedrol1908.tieba/ {print $2}' build/launch.txt | tail -1)
  ps -p "$pid" -o pid=,comm= | tee -a build/process.txt
done
test "$(grep -c 'Tieba' build/process.txt)" -ge "${#screens[@]}"
