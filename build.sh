#!/bin/bash
# Check the layout maths, compile District and assemble a signed .app bundle (no Xcode required).
set -euo pipefail
cd "$(dirname "$0")"

APP="build/District.app"
BIN="$APP/Contents/MacOS/District"
IDENTITY="District Dev"
KEYCHAIN="$HOME/Library/Keychains/district-signing.keychain-db"
KEYCHAIN_PASSWORD="district"

mkdir -p build
echo "→ checking layout maths…"
swiftc src/Layout.swift src/Similar.swift verify/main.swift -o build/layout-check
./build/layout-check

echo "→ compiling…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 \
  src/Layout.swift src/Screens.swift src/WindowMover.swift src/DragSnap.swift src/HotKeys.swift src/Similar.swift src/WindowGroups.swift src/GlassPanel.swift src/main.swift \
  -framework AppKit -framework Carbon -framework ServiceManagement \
  -o "$BIN"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>District</string>
  <key>CFBundleDisplayName</key><string>District</string>
  <key>CFBundleIdentifier</key><string>com.mitchell.district</string>
  <key>CFBundleExecutable</key><string>District</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
cp LICENSE-THIRD-PARTY.md "$APP/Contents/Resources/"

# Sign with the stable self-signed certificate so the Accessibility grant survives rebuilds.
if security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  codesign --force --sign "$IDENTITY" --keychain "$KEYCHAIN" "$APP"
  echo "✓ signed with \"$IDENTITY\""
else
  codesign --force --sign - "$APP"
  echo "! ad-hoc signed: run ./setup-signing.sh once, or Accessibility must be re-granted after every build"
fi

echo "✓ built: $APP"
