#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sh Scripts/build.sh --universal
stage=$(mktemp -d .build/dmg.XXXXXXXX)
mount="$PWD/$stage/mounted"
mounted=false
cleanup() {
    if [ "$mounted" = true ]; then
        hdiutil detach "$mount" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
tools=.build/dmg-tools
if [ ! -x "$tools/bin/python" ]; then python3 -m venv "$tools"; fi
if ! "$tools/bin/python" -c 'import ds_store, mac_alias' 2>/dev/null; then
    "$tools/bin/pip" install ds-store==1.3.1 mac-alias==2.2.2
fi
mkdir "$stage/volume"
app="$stage/volume/SiliconPulse.app"
ditto .build/SiliconPulse.app "$app"
ln -s /Applications "$stage/volume/Applications"
archs=$(lipo -archs "$app/Contents/MacOS/SiliconPulse")
for arch in arm64 x86_64; do
    case " $archs " in *" $arch "*) ;; *) echo "Missing $arch" >&2; exit 1 ;; esac
done
if [ -n "${DEVELOPER_ID:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$app"
fi
codesign --verify --strict --all-architectures "$app"
image="$stage/SiliconPulse.dmg"
mkdir "$stage/volume/.background"
swiftc -module-cache-path .build/cache Scripts/InstallerBackground.swift -o "$stage/background"
"$stage/background" "$stage/volume/.background/install.tiff"
cp Shared/SiliconPulse.icns "$stage/volume/.VolumeIcon.icns"
hdiutil create -volname "SiliconPulse v1.0" -srcfolder "$stage/volume" -fs HFS+ -format UDRW -size 32m "$stage/edit.dmg"
hdiutil attach -nobrowse -noautoopen -mountpoint "$mount" "$stage/edit.dmg"
mounted=true
SetFile -a C "$mount"
"$tools/bin/python" Scripts/layout.py "$mount"
hdiutil detach "$mount"
mounted=false
hdiutil convert "$stage/edit.dmg" -format UDZO -o "$image"
if [ -n "${DEVELOPER_ID:-}" ]; then
    codesign --timestamp --sign "$DEVELOPER_ID" "$image"
    codesign --verify "$image"
fi
hdiutil verify "$image"
mkdir -p Downloads
mv -f "$image" Downloads/SiliconPulse.dmg
echo "Created Downloads/SiliconPulse.dmg"
