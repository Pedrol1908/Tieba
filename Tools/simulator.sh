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
xcrun simctl launch "$device" "$id" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN | tee build/launch.txt
sleep 13
xcrun simctl io "$device" screenshot build/home.png
xcrun simctl ui "$device" appearance dark
xcrun simctl openurl "$device" 'tieba-lite://f?kw=%E8%8B%B9%E6%9E%9C'
sleep 9
xcrun simctl io "$device" screenshot build/forum.png
pid=$(awk -F': ' '/io.github.pedrol1908.tieba/ {print $2}' build/launch.txt | tail -1)
ps -p "$pid" -o pid=,comm= | tee build/process.txt
grep -F 'Tieba' build/process.txt
