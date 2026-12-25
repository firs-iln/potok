#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/mod
flags=(-module-cache-path "$PWD/.build/mod" -target arm64-apple-macosx14.0 -swift-version 5)
if [[ -f .build/overlay.json ]]; then
    flags+=(-vfsoverlay "$PWD/.build/overlay.json" -Xcc -ivfsoverlay -Xcc "$PWD/.build/overlay.json")
fi
swiftc "${flags[@]}" Tools/VerifyUpdate.swift -o .build/VerifyUpdate
.build/VerifyUpdate Sources/Info.plist "$1" "$2"
