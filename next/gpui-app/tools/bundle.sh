#!/bin/sh
# bundle.sh — builds dist/Huddle GPUI.app from the release binary.
set -e
cd "$(dirname "$0")/.."
cargo build --release
APP="dist/Huddle GPUI.app"
rm -rf "$APP" target/icon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" target/icon.iconset
cp target/release/huddle-gpui "$APP/Contents/MacOS/huddle-gpui"
swift tools/icon.swift target/icon-1024.png
for z in 16 32 128 256 512; do
  sips -z $z $z target/icon-1024.png --out target/icon.iconset/icon_${z}x${z}.png >/dev/null
  sips -z $((z*2)) $((z*2)) target/icon-1024.png --out target/icon.iconset/icon_${z}x${z}@2x.png >/dev/null
done
iconutil -c icns target/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Huddle GPUI</string>
  <key>CFBundleDisplayName</key><string>Huddle GPUI</string>
  <key>CFBundleIdentifier</key><string>dev.huddle.next.gpui</string>
  <key>CFBundleExecutable</key><string>huddle-gpui</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force -s - "$APP" >/dev/null 2>&1 || true
echo "built $APP"
