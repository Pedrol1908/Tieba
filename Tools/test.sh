#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun swiftc -swift-version 5 iOS/Wire.swift Tests/main.swift -o build/tests
build/tests
