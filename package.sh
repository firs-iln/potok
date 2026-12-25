#!/bin/bash
# Produce a self-contained release, keeping every personal file outside the staging tree.
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/Поток.app"
/usr/bin/codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
name="Potok-$version-macOS-arm64"
src="Potok-$version-source"
dest="$PWD/dist"
mkdir -p "$dest" .build
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
release="$work/$name"
mkdir -p "$release/Лицензии" "$work/$src"/{Sources,Packaging,Tools,Tests}
ditto --noextattr --norsrc "$app" "$release/Поток.app"
cp Packaging/Install.txt "$release/Инструкция.txt"
cp Packaging/{THIRD_PARTY.md,requirements.lock,build-ffmpeg.sh} .build/vendor/ffmpeg-9.1.tar.xz \
   "$app/Contents/Resources/runtime/FFmpeg-LICENSE.txt" "$release/Лицензии/"
cp .gitignore README.md Preview.png build.sh test.sh package.sh "$work/$src/"
cp Sources/{Console,Glass,Layouts,ModeButton,Potok,Runtime,Session,SetupViews,Signal}.swift \
   Sources/{components,engine,separate_uvr}.py Sources/Info.plist "$work/$src/Sources/"
cp Tools/Icon.swift "$work/$src/Tools/"
cp Packaging/{Install.txt,THIRD_PARTY.md,requirements.lock,build-ffmpeg.sh,runtime.py} "$work/$src/Packaging/"
cp Tests/{test_engine.py,mock_components.py,mock_engine.py,SessionTests.swift} "$work/$src/Tests/"
for part in engine.py separate_uvr.py components.py; do cmp "Sources/$part" "$app/Contents/Resources/$part"; done
cmp Sources/Info.plist "$app/Contents/Info.plist"
cmp .build/Potok "$app/Contents/MacOS/Potok" >/dev/null 2>&1 || {
    # A signed executable has a different signature than swiftc output.
    for source in Sources/*.swift Tools/Icon.swift Packaging/requirements.lock Packaging/runtime.py Packaging/build-ffmpeg.sh; do
        if [[ "$source" -nt "$app/Contents/MacOS/Potok" ]]; then echo "Повторите ./build.sh" >&2; exit 1; fi
    done
}
cd "$work"
for archive in "$src" "$name"; do
    ditto --norsrc --noextattr -c -k --keepParent "$archive" "$archive.zip"
    unzip -tq "$archive.zip"
done
files=("$name.zip" "$src.zip")
if [[ ${1:-} == --dmg ]]; then
    ln -s /Applications "$release/Applications"
    hdiutil create -quiet -volname "Поток $version" -srcfolder "$release" -fs HFS+ -format UDZO "$name.dmg"
    hdiutil verify -quiet "$name.dmg"
    files+=("$name.dmg")
fi
shasum -a 256 "${files[@]}" > SHA256SUMS
for file in "${files[@]}" SHA256SUMS; do mv "$file" "$dest/$file"; done
cd "$dest"
shasum -a 256 -c SHA256SUMS
