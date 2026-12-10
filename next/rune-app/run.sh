#!/bin/sh
# Builds huddle-rune (release), wraps it in dist/Huddle Rune.app and opens it.
#   ./run.sh            demo: private socket ~/.huddle/next-rune.sock, three sample calls
#   ./run.sh --live     answers the real huddle hook on ~/.huddle/gui.sock (quit the Swift Huddle first)
#   ./run.sh --bundle   only build the .app
set -e
cd "$(dirname "$0")"
echo "Building Huddle Rune (first build takes a few minutes)…"; cargo build --release
(cd ../core && cargo build --release --bin huddle-send)

APP="dist/Huddle Rune.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp target/release/huddle-rune "$APP/Contents/MacOS/huddle-rune"
if [ ! -f dist/AppIcon.icns ]; then
  rm -rf dist/icon.iconset && mkdir -p dist/icon.iconset
  for s in 16 32 128 256 512; do
    for k in 1 2; do
      n=icon_${s}x${s}; [ $k = 2 ] && n=${n}@2x
      target/release/huddle-rune --scene icon --size ${s}x${s} --scale $k --snap dist/icon.raw.png >/dev/null 2>&1
      ffmpeg -loglevel error -y -i dist/icon.raw.png -vf colorkey=black:0.02:0.0,format=rgba dist/icon.iconset/$n.png
    done
  done
  iconutil -c icns dist/icon.iconset -o dist/AppIcon.icns
fi
cp dist/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Huddle Rune</string>
  <key>CFBundleDisplayName</key><string>Huddle Rune</string>
  <key>CFBundleIdentifier</key><string>dev.huddle.next.rune</string>
  <key>CFBundleExecutable</key><string>huddle-rune</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
codesign -s - --force "$APP" >/dev/null 2>&1 || true

[ "$1" = "--bundle" ] && exit 0
open -n "$APP" --args "$@"
