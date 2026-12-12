#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"].startswith("iPhone")))')
xcrun simctl boot "$device"
xcodebuild -quiet -project Yunjian.xcodeproj -scheme Yunjian -configuration Debug -destination "id=$device" -derivedDataPath build/sim build
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" build/sim/Build/Products/Debug-iphonesimulator/Yunjian.app
app=io.github.yunqishuhai.yunjian
pid=$(xcrun simctl launch "$device" "$app" | awk '{print $NF}')
sleep 6
kill -0 "$pid"
xcrun simctl io "$device" screenshot build/login.png
