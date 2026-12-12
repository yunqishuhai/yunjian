#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
icon=Assets.xcassets/AppIcon.appiconset
login=Assets.xcassets/LoginIcon.imageset
source_icon=../app/src/main/res/drawable-nodpi/yunjian_icon.webp
mkdir -p "$icon" "$login" build/Payload
sips -s format png -z 1024 1024 "$source_icon" --out "$icon/Icon.png"
sips -s format png -z 240 240 "$source_icon" --out "$login/LoginIcon.png"
echo '{"images":[{"filename":"LoginIcon.png","idiom":"universal","scale":"1x"}],"info":{"author":"xcode","version":1}}' > "$login/Contents.json"
echo '{"info":{"author":"xcode","version":1}}' > Assets.xcassets/Contents.json
echo '{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$icon/Contents.json"
xcodegen generate
xcodebuild -quiet -project Yunjian.xcodeproj -scheme Yunjian -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/device CODE_SIGNING_ALLOWED=NO build
cd build
app=Payload/Yunjian.app
ditto device/Build/Products/Release-iphoneos/Yunjian.app "$app"
test -s "$app/protocol.properties"
test -s "$app/Assets.car"
lipo "$app/Yunjian" -verify_arch arm64
plutil -lint "$app/Info.plist"
ditto -c -k --keepParent Payload Yunjian.ipa
unzip -tq Yunjian.ipa
shasum -a 256 Yunjian.ipa
