#!/bin/bash
# Local development builds only. No certificate, account password or private key arguments.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
if [[ $# -ne 3 || ! "$1" =~ ^[A-Z0-9]{10}$ || ! "$2" =~ ^[A-Za-z0-9][A-Za-z0-9-]*(\.[A-Za-z0-9][A-Za-z0-9-]*)+$ || ! "$3" =~ ^[1-9][0-9]*$ ]]; then
  echo "Usage: bash Tools/signed_device.sh TEAMID1234 com.example.Tieba BUILD_NUMBER" >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  echo "This command requires macOS, Xcode and a local Apple Development signing identity." >&2
  exit 2
fi
team="$1"
bundle="$2"
number="$3"
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
test "${sdk%%.*}" -ge 27
mkdir -p build
stage=$(mktemp -d "$PWD/build/development.XXXXXX")
app="$stage/Payload/Tieba.app"
mkdir -p "$stage/Payload"
# Xcode uses existing local development profiles. There is no account sign-in or device registration here.
xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build/signed-device -quiet \
  CODE_SIGN_STYLE=Automatic CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
  CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$team" \
  PRODUCT_BUNDLE_IDENTIFIER="$bundle" CURRENT_PROJECT_VERSION="$number" build
ditto build/signed-device/Build/Products/Release-iphoneos/Tieba.app "$app"
codesign --verify --deep --strict "$app"
lipo "$app/Tieba" -verify_arch arm64
test "$(plutil -extract DTSDKName raw "$app/Info.plist")" = "iphoneos$sdk"
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$number"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$bundle"
test -s "$app/embedded.mobileprovision"
security cms -D -i "$app/embedded.mobileprovision" | python3 Tools/check_development_profile.py "$team" "$bundle"
(cd "$stage" && zip -qry Tieba-development.ipa Payload && unzip -tq Tieba-development.ipa &&
  shasum -a 256 Tieba-development.ipa > SHA256SUMS)
printf 'Local development IPA: %s/Tieba-development.ipa\n' "$stage"
