#!/bin/sh
# Installs Huddle (the macOS GUI and its Claude Code hook). Builds on your Mac with the Command Line Tools, so nothing is downloaded unsigned.
#   curl -fsSL https://raw.githubusercontent.com/saimageshvar/huddle/master/install.sh | sh
# Env: HUDDLE_REPO (owner/name), HUDDLE_REF (branch or tag), HUDDLE_APP_DIR (default ~/Applications), HUDDLE_SRC (a local checkout, skips the download)
set -e
[ "$(uname -s)" = Darwin ] || { echo "Huddle is macOS only." >&2; exit 1; }
command -v swiftc >/dev/null 2>&1 || { echo "swiftc not found. Run: xcode-select --install, then run this again." >&2; exit 1; }

REPO=${HUDDLE_REPO:-saimageshvar/huddle}
REF=${HUDDLE_REF:-master}
DEST=${HUDDLE_APP_DIR:-$HOME/Applications}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if [ -n "$HUDDLE_SRC" ]; then
  SRC=$HUDDLE_SRC
else
  echo "Downloading $REPO@$REF ..."
  curl -fsSL "https://github.com/$REPO/archive/$REF.tar.gz" | tar xz -C "$WORK" --strip-components=1
  SRC=$WORK
fi

echo "Building Huddle.app (about a minute) ..."
BUILD=$WORK/build
mkdir -p "$BUILD"
cp -R "$SRC/gui/." "$BUILD/"
[ "$SRC" = "$WORK" ] || { mkdir -p "$WORK/prompt" && cp "$SRC"/prompt/*.md "$WORK/prompt/"; }
rm -rf "$BUILD/build.noindex"
sh "$BUILD/build.sh" >"$WORK/build.log" 2>&1 || { cat "$WORK/build.log" >&2; echo "Build failed." >&2; exit 1; }

mkdir -p "$DEST"
pkill -x Huddle 2>/dev/null || true
rm -rf "$DEST/Huddle.app"
cp -R "$BUILD/build.noindex/Huddle.app" "$DEST/Huddle.app"
echo "Installed $DEST/Huddle.app"

"$DEST/Huddle.app/Contents/MacOS/huddle-hook" setup
