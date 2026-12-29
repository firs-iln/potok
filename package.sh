#!/bin/bash
# Produce a self-contained release, keeping every personal file outside the staging tree.
set -euo pipefail
cd "$(dirname "$0")"
app="${POTOK_APP:-$PWD/Поток.app}"
dmg=0
updates=0
for option in "$@"; do
    case "$option" in
        --dmg) dmg=1 ;;
        --updates) updates=1 ;;
        *) echo "Usage: ./package.sh [--dmg] [--updates]" >&2; exit 2 ;;
    esac
done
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
   "$app/Contents/Resources/runtime/FFmpeg-LICENSE.txt" "$app/Contents/Resources/Sparkle-LICENSE.txt" "$release/Лицензии/"
cp .gitignore README.md README.en.md Logo.png Preview.png build.sh test.sh package.sh release.sh "$work/$src/"
cp Sources/{Console,Glass,Jobs,QueueView,Layouts,ModeButton,Potok,Runtime,Session,SetupViews,Signal,Updates}.swift \
   Sources/{components,engine,separate_uvr}.py Sources/Info.plist "$work/$src/Sources/"
cp Tools/{Icon,VerifyUpdate}.swift "$work/$src/Tools/"
cp Packaging/{Install.txt,THIRD_PARTY.md,requirements.lock,build-ffmpeg.sh,runtime.py,sparkle.sh,verify-update.sh,Changes.html} "$work/$src/Packaging/"
cp Tests/{test_engine.py,mock_components.py,mock_engine.py,SessionTests.swift} "$work/$src/Tests/"
for part in engine.py separate_uvr.py components.py; do cmp "Sources/$part" "$app/Contents/Resources/$part"; done
cmp Sources/Info.plist "$app/Contents/Info.plist"
cmp .build/Potok "$app/Contents/MacOS/Potok" >/dev/null 2>&1 || {
    # A signed executable has a different signature than swiftc output.
    for source in Sources/*.swift Tools/Icon.swift Packaging/requirements.lock Packaging/runtime.py Packaging/build-ffmpeg.sh; do
        if [[ "$source" -nt "$app/Contents/MacOS/Potok" ]]; then echo "Повторите ./build.sh" >&2; exit 1; fi
    done
}
ditto --norsrc --noextattr -c -k --keepParent "$work/$src" "$work/$src.zip"
# Sparkle expects a single .app at the top level, without a wrapper directory.
ditto --norsrc --noextattr -c -k "$release" "$work/$name.zip"
unzip -tq "$work/$src.zip"
unzip -tq "$work/$name.zip"
files=("$name.zip" "$src.zip")
if [[ "$updates" == 1 ]]; then
    sparkle=$(Packaging/sparkle.sh)
    feed="$work/updates"
    mkdir "$feed"
    ln "$work/$name.zip" "$feed/$name.zip"
    cp Packaging/Changes.html "$feed/$name.html"
    "$sparkle/bin/generate_appcast" --account local.aiproduce.potok --maximum-deltas 0 \
        --download-url-prefix "https://github.com/firs-iln/potok/releases/download/v$version/" \
        --embed-release-notes "$feed"
    Packaging/verify-update.sh "$feed/appcast.xml" "$work/$name.zip"
    mv "$feed/appcast.xml" "$work/appcast.xml"
    files+=(appcast.xml)
fi
cd "$work"
if [[ "$dmg" == 1 ]]; then
    ln -s /Applications "$release/Applications"
    hdiutil create -quiet -volname "Поток $version" -srcfolder "$release" -fs HFS+ -format UDZO "$name.dmg"
    hdiutil verify -quiet "$name.dmg"
    files+=("$name.dmg")
fi
shasum -a 256 "${files[@]}" > SHA256SUMS
for file in "${files[@]}" SHA256SUMS; do mv "$file" "$dest/$file"; done
cd "$dest"
shasum -a 256 -c SHA256SUMS
