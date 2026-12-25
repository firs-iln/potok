#!/bin/bash
# Check the finished artifacts offline. Publishing requires an explicit --publish.
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--publish" ) ]]; then
    echo "Usage: ./release.sh [--publish]" >&2
    exit 2
fi
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Sources/Info.plist)
repo=firs-iln/potok
tag="v$version"
name="Potok-$version-macOS-arm64"
src="Potok-$version-source"
artifacts=("$name.zip" "$src.zip" "appcast.xml" "$name.dmg")
(cd dist && shasum -a 256 "${artifacts[@]}" | cmp SHA256SUMS -)
Packaging/verify-update.sh dist/appcast.xml "dist/$name.zip"
hdiutil verify -quiet "dist/$name.dmg"
/usr/bin/python3 - "$src" "$name" <<'PY'
from pathlib import Path
import subprocess, sys, tempfile, zipfile
src,name = sys.argv[1:]
with zipfile.ZipFile('dist/'+src+'.zip') as z:
    for entry in z.namelist():
        if entry.endswith('/'):
            continue
        path = Path(entry).relative_to(src)
        if '..' in path.parts or path.is_symlink() or path.read_bytes() != z.read(entry):
            raise SystemExit('Source mismatch: '+str(path))
# Use the native extractor to preserve Cyrillic paths and framework symlinks.
with tempfile.TemporaryDirectory(dir='.build') as temp:
    subprocess.run(['/usr/bin/ditto','-x','-k','dist/'+name+'.zip',temp],check=True)
    app = Path(temp)/'Поток.app'
    subprocess.run(['/usr/bin/codesign','--verify','--deep','--strict',str(app)],check=True)
    if (app/'Contents/Info.plist').read_bytes() != Path('Sources/Info.plist').read_bytes():
        raise SystemExit('App metadata mismatch')
    if not (app/'Contents/Frameworks/Sparkle.framework/Sparkle').is_file():
        raise SystemExit('Sparkle is missing')
PY
echo "Verified $tag"
[[ ${1:-} == --publish ]] || exit 0
[[ "$(git rev-parse "$tag^{commit}")" == "$(git rev-parse HEAD)" && -z "$(git status --porcelain)" ]] || {
    echo "The release tag must match the clean working tree" >&2
    exit 1
}
remote=$(gh api "repos/$repo/commits/$tag" --jq .sha)
[[ "$remote" == "$(git rev-parse HEAD)" ]] || { echo "Remote tag mismatch" >&2; exit 1; }
notes=$(mktemp "$PWD/.build/notes.XXXXXX")
cat > "$notes" <<EOF
**[Скачать для Mac · DMG](https://github.com/$repo/releases/download/$tag/$name.dmg)** · [ZIP](https://github.com/$repo/releases/download/$tag/$name.zip) · [English guide](https://github.com/$repo/blob/$tag/README.en.md)

Для Mac с Apple Silicon и macOS 14 или новее. Откройте DMG и перетащите «Поток» в «Программы». Если у вас версия 1.4, закройте её и замените вручную. Начиная с версии 1.5 обновления появятся в самом приложении.

> [!IMPORTANT]
> Сборка подписана локально без заверения Apple. При первом запуске macOS может показать предупреждение. [Подробнее](https://support.apple.com/ru-ru/102445)

$(cat Packaging/Changes.html)

[Инструкция](https://github.com/$repo/blob/$tag/README.md) · [Контрольные суммы](https://github.com/$repo/releases/download/$tag/SHA256SUMS)
EOF
cd dist
gh release create "$tag" --repo "$repo" --verify-tag --latest --title "Поток $version для macOS" \
    --notes-file "$notes" "${artifacts[@]}" SHA256SUMS
