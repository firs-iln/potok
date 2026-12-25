#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(uname -m) != arm64 ]]; then
    echo "Для сборки нужен Mac с Apple Silicon и терминал arm64." >&2
    exit 1
fi
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--stage" ) ]]; then echo "Usage: ./build.sh [--stage]" >&2; exit 2; fi
/usr/bin/python3 -I -B Packaging/runtime.py
sparkle=$(Packaging/sparkle.sh)
output="$PWD/Поток.app"
if [[ ${1:-} == --stage ]]; then output="$PWD/.build/ship/Поток.app"; fi
work=$(mktemp -d "$PWD/.build/bundle.XXXXXX")
APP="$work/Поток.app/Contents"
mkdir -p .build/mod .build/Potok.iconset "$APP/MacOS" "$APP/Resources" "$(dirname "$output")"
flags=(-module-cache-path "$PWD/.build/mod" -target "$(uname -m)-apple-macosx14.0" -swift-version 5)
# Some CLT installations include two definitions. Mask only the duplicate for this build.
includes="$(xcode-select -p)/usr/include/swift"
if grep -qs 'module SwiftBridging' "$includes/bridging.modulemap" && grep -qs 'module SwiftBridging' "$includes/module.modulemap"; then
    echo '// Defined in bridging.modulemap' > .build/empty.modulemap
    /usr/bin/python3 -c 'import json,sys; print(json.dumps({"version":0,"roots":[{"type":"file","name":sys.argv[1],"external-contents":sys.argv[2]}]}))' "$includes/module.modulemap" "$PWD/.build/empty.modulemap" > .build/overlay.json
    flags+=(-vfsoverlay "$PWD/.build/overlay.json" -Xcc -ivfsoverlay -Xcc "$PWD/.build/overlay.json")
fi
swiftc "${flags[@]}" -F "$sparkle" -framework Sparkle -Xlinker -rpath \
    -Xlinker @executable_path/../Frameworks Sources/*.swift -o .build/Potok
if [[ ! -e .build/Potok.icns || Tools/Icon.swift -nt .build/Potok.icns ]]; then
    swiftc "${flags[@]}" Tools/Icon.swift -o .build/Icon
    .build/Icon .build/Potok.iconset .build/Potok.icns
fi
install -m 755 .build/Potok "$APP/MacOS/Potok"
install -m 644 .build/Potok.icns Sources/engine.py Sources/separate_uvr.py Sources/components.py "$APP/Resources/"
install -m 644 Sources/Info.plist "$APP/"
plutil -lint "$APP/Info.plist"
ditto --noextattr --norsrc .build/vendor/runtime "$APP/Resources/runtime"
mkdir -p "$APP/Frameworks"
ditto --noextattr --norsrc "$sparkle/Sparkle.framework" "$APP/Frameworks/Sparkle.framework"
install -m 644 "$sparkle/LICENSE" "$APP/Resources/Sparkle-LICENSE.txt"
codesign --force --sign - --timestamp=none "$work/Поток.app"
codesign --verify --deep --strict "$work/Поток.app"
if [[ -e "$output" ]]; then mv "$output" "$work/previous-bundle"; fi
if ! mv "$work/Поток.app" "$output"; then
    if [[ -d "$work/previous-bundle" ]]; then mv "$work/previous-bundle" "$output"; fi
    exit 1
fi
echo "Сборка готова · $output"
