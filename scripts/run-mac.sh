#!/bin/bash
# Builds Hearsay as a Mac Catalyst app (phone-sized window) and opens it.
# Needs only the Xcode Command Line Tools, not full Xcode.
# Usage: scripts/run-mac.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# SwiftUI in the macOS 27 SDK needs macro plugins that ship only with full
# Xcode, so prefer a 26.x SDK from the Command Line Tools.
SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk 2>/dev/null | sort -V | tail -n 1)
if [ -z "$SDK" ]; then
  echo "No macOS 26 SDK found in Command Line Tools." >&2
  exit 1
fi

APP=build/Hearsay-mac.app
mkdir -p "$APP/Contents/MacOS"

echo "Building with $(basename "$SDK")..."
swiftc -sdk "$SDK" -target arm64-apple-ios26.0-macabi \
  -F "$SDK/System/iOSSupport/System/Library/Frameworks" \
  -I "$SDK/System/iOSSupport/usr/lib/swift" \
  -L "$SDK/System/iOSSupport/usr/lib/swift" \
  -Xlinker -rpath -Xlinker /System/iOSSupport/usr/lib/swift \
  -swift-version 6 -O -parse-as-library \
  $(find Hearsay -name "*.swift") \
  -o "$APP/Contents/MacOS/Hearsay"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Hearsay</string>
<key>CFBundleIdentifier</key><string>com.omdwivedi.Hearsay</string>
<key>CFBundleName</key><string>Hearsay</string>
<key>CFBundleDisplayName</key><string>Hearsay</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>UIDeviceFamily</key><array><integer>2</integer><integer>6</integer></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST

codesign -s - --force "$APP" 2>/dev/null
pkill -f "$APP/Contents/MacOS/Hearsay" 2>/dev/null && sleep 1 || true
open "$APP"
echo "Launched $APP"
