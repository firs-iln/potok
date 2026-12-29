#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export POTOK_APP="${POTOK_APP:-$PWD/Поток.app}"
bin="$POTOK_APP/Contents/Resources/runtime/bin"
[[ -x "$bin/python3.12" ]] || { echo "Сначала запустите ./build.sh" >&2; exit 1; }
mkdir -p .build
work=$(mktemp -d "$PWD/.build/session.XXXXXX")
mkdir -p "$work/runtime/bin"
ln -s "$bin/python3.12" "$work/runtime/bin/python3.12"
cp Tests/mock_engine.py "$work/engine.py"
cp Tests/mock_components.py "$work/components.py"
flags=(-module-cache-path "$PWD/.build/mod" -target arm64-apple-macosx14.0 -swift-version 5)
if [[ -f .build/overlay.json ]]; then
    flags+=(-vfsoverlay "$PWD/.build/overlay.json" -Xcc -ivfsoverlay -Xcc "$PWD/.build/overlay.json")
fi
frameworks="$POTOK_APP/Contents/Frameworks"
swiftc "${flags[@]}" -F "$frameworks" -framework Sparkle -Xlinker -rpath -Xlinker "$frameworks" \
    Sources/{Runtime,Jobs,Session,Updates}.swift Tests/SessionTests.swift -o "$work/SessionTests"
"$work/SessionTests"
export YTDLP_NO_PLUGINS=1
"$bin/python3.12" -I -B Tests/test_engine.py
