#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
cp iOS/Schema.json iOS/Emotes.json build/
xcrun swiftc -swift-version 5 iOS/{Wire,Transport,Models,Repository,Analysis,ThemePalette,Gallery,Wallpapers}.swift Tests/*.swift -o build/tests
build/tests
xcrun swiftc -swift-version 5 -D OFFLINE_TRANSPORT iOS/{Wire,Transport,Models,Repository,Gallery}.swift Tests/Offline/*.swift -o build/offline
build/offline
