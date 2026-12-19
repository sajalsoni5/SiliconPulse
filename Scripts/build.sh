#!/bin/sh
set -eu
if [ -d /Library/Developer/CommandLineTools ]; then export DEVELOPER_DIR=/Library/Developer/CommandLineTools; fi
cd "$(dirname "$0")/.."
app=".build/SiliconPulse.app"
mkdir -p "$app/Contents/MacOS"
swiftc -O -target "$(uname -m)-apple-macos14.0" -module-cache-path .build/cache App/*.swift -o "$app/Contents/MacOS/SiliconPulse"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SiliconPulse</string>
<key>CFBundleIdentifier</key><string>com.example.MacPerformance.local</string>
<key>CFBundleName</key><string>SiliconPulse</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
mkdir -p "$app/Contents/Resources"
cp PrivacyInfo.xcprivacy "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
