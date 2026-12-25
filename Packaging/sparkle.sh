#!/bin/bash
# Called by the build and release scripts. Only the framework goes in the app.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
sha=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
cache="$PWD/.build/vendor"
mkdir -p "$cache"
archive="$cache/Sparkle-$version.tar.xz"
verify() { [[ -f "$1" && "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$sha" ]]; }
if ! verify "$archive"; then
    url="https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz"
    curl -fLsS --proto '=https' --proto-redir '=https' --retry 3 --max-time 300 "$url" -o "$archive.partial"
    verify "$archive.partial" || { echo "Sparkle checksum mismatch" >&2; exit 1; }
    mv "$archive.partial" "$archive"
fi
# Extract fresh tools from the pinned archive before any Keychain access.
dir="$(mktemp -d "$cache/sparkle.XXXXXX")"
tar -xf "$archive" -C "$dir" ./Sparkle.framework ./bin ./LICENSE
codesign --verify --deep --strict "$dir/Sparkle.framework"
echo "$dir"
