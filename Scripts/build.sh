#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app=".build/SiliconPulse.app"
mkdir -p "$app/Contents/MacOS"
build_arch() {
    swiftc -O -target "$1-apple-macos14.0" -module-cache-path .build/cache App/*.swift -o "$2"
}
binary="$app/Contents/MacOS/SiliconPulse"
if [ "${1:-}" = "--universal" ]; then
    build_arch arm64 .build/SiliconPulse-arm64
    build_arch x86_64 .build/SiliconPulse-x86_64
    lipo -create .build/SiliconPulse-arm64 .build/SiliconPulse-x86_64 -output "$binary"
else
    build_arch "$(uname -m)" "$binary"
fi
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SiliconPulse</string>
<key>CFBundleIdentifier</key><string>com.sajalsoni.SiliconPulse</string>
<key>CFBundleIconFile</key><string>SiliconPulse.icns</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleName</key><string>SiliconPulse</string>
<key>CFBundleDisplayName</key><string>SiliconPulse</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
mkdir -p "$app/Contents/Resources"
if [ Shared/app_icon.png -nt Shared/SiliconPulse.icns ]; then sh Scripts/icon.sh; fi
resources="$app/Contents/Resources"
cp PrivacyInfo.xcprivacy "$resources/"
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool Shared/Assets.xcassets --compile "$resources" --platform macosx \
        --minimum-deployment-target 14.0 --app-icon AppIcon \
        --output-partial-info-plist .build/icon.plist --output-format human-readable-text
    plutil -replace CFBundleIconFile -string AppIcon "$app/Contents/Info.plist"
    plutil -insert CFBundleIconName -string AppIcon "$app/Contents/Info.plist"
else
    cp Shared/SiliconPulse.icns "$resources/"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
