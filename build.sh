#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/PingPulse.app"
SRC="$ROOT/PingPulseSource"
MACOS="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"

mkdir -p "$MACOS" "$RES"

echo "Compiling PingPulse (SwiftUI, macOS 14+)…"
xcrun swiftc \
  -O \
  -swift-version 5 \
  -parse-as-library \
  -target arm64-apple-macosx14.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  -framework SwiftUI -framework AppKit -framework Combine -framework Charts -framework CryptoKit -framework Network -framework Security -framework Foundation -framework WebKit -framework CoreText \
  -o "$MACOS/PingPulse" \
  "$SRC"/*.swift

cp "$SRC/AppIcon.icns" "$RES/AppIcon.icns"

# Bundle the Dove design fonts (Fraunces, Space Grotesk, IBM Plex Sans, JetBrains Mono)
if [ -d "$SRC/fonts" ]; then
  mkdir -p "$RES/fonts"
  cp "$SRC"/fonts/*.ttf "$RES/fonts/" 2>/dev/null || true
fi

# Bundle the Xray-core engine used by the V2Ray client
mkdir -p "$RES/bin"
if [ -f "$SRC/vendor/xray" ]; then
  cp "$SRC/vendor/xray" "$RES/bin/xray"
  chmod +x "$RES/bin/xray"
  codesign --force --sign - "$RES/bin/xray" >/dev/null 2>&1 || true
fi
if [ -f "$SRC/vendor/sing-box" ]; then
  cp "$SRC/vendor/sing-box" "$RES/bin/sing-box"
  chmod +x "$RES/bin/sing-box"
  codesign --force --sign - "$RES/bin/sing-box" >/dev/null 2>&1 || true
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PingPulse</string>
    <key>CFBundleIdentifier</key>
    <string>com.pingpulse.mac</string>
    <key>CFBundleName</key>
    <string>PingPulse</string>
    <key>CFBundleDisplayName</key>
    <string>PingPulse</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.3.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSRequiresAquaSystemAppearance</key>
    <false/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc sign so macOS launches it cleanly on Apple Silicon
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "Built: $APP"
