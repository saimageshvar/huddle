#!/bin/sh
# e2e.sh <out-dir> <keys...> — start the app empty, send fixture $FIX (default 0) with huddle-send,
# press the keys into our app only, screenshot, then print what the hook received.
cd "$(dirname "$0")/.."
OUT=$1; shift
export HUDDLE_HOME=/tmp/hn-gpui
mkdir -p $HUDDLE_HOME
target/debug/huddle-gpui --empty --theme ${THEME:-light} > $OUT/app.out 2>&1 & P=$!
sleep 2.5
target/core/debug/huddle-send --socket $HUDDLE_HOME/next-gpui.sock ${FIX:-0} > $OUT/send.out 2>&1 & Q=$!
sleep 1.5
for k in "$@"; do
  case $k in
    shot:*) screencapture -x -o -l "$(target/winid $P)" "$OUT/${k#shot:}.png" ;;
    sleep:*) sleep "${k#sleep:}" ;;
    text:*) t=${k#text:}; i=0; while [ $i -lt ${#t} ]; do c=$(printf '%s' "$t" | cut -c$((i+1))); [ "$c" = " " ] && c=space; agent-desktop press --app huddle-gpui "$c" >/dev/null; i=$((i+1)); done ;;
    *) agent-desktop press --app huddle-gpui "$k" | grep -q '"ok":true' || echo "press $k failed"; sleep 0.25 ;;
  esac
done
sleep 1
echo "--- hook received:"; cat $OUT/send.out
kill $Q 2>/dev/null; kill $P 2>/dev/null; wait 2>/dev/null
