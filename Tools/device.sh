#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
test "${sdk%%.*}" -ge 27
mkdir -p build
xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build/device -quiet \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
stage=$(mktemp -d "$PWD/build/export.XXXXXX")
app="$stage/Payload/Tieba.app"
mkdir -p "$stage/Payload"
ditto build/device/Build/Products/Release-iphoneos/Tieba.app "$app"
lipo "$app/Tieba" -verify_arch arm64
vtool -show-build "$app/Tieba"
test "$(plutil -extract DTSDKName raw "$app/Info.plist")" = "iphoneos$sdk"
test "$(plutil -extract DTPlatformName raw "$app/Info.plist")" = "iphoneos"
test "$(plutil -extract MinimumOSVersion raw "$app/Info.plist")" = "27.0"
for f in Schema.json Emotes.json Assets.car PrivacyInfo.xcprivacy LICENSE Tieba; do test -s "$app/$f"; done
(cd "$stage" && zip -qr Tieba-unsigned.ipa Payload)
cp "$stage/Tieba-unsigned.ipa" build/
(cd build && unzip -tq Tieba-unsigned.ipa && shasum -a 256 Tieba-unsigned.ipa | tee SHA256SUMS)
