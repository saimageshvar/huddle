#!/bin/sh
# shot.sh <state> <light|dark> <out.png> [wait-seconds] — launch in a preset state, capture only our window, quit.
set -e
cd "$(dirname "$0")/.."
BIN=${BIN:-target/debug/huddle-gpui}
[ -x target/winid ] || swiftc -O tools/winid.swift -o target/winid
export HUDDLE_HOME=${HUDDLE_HOME:-/tmp/hn-gpui-shots}
"$BIN" --shot "$1" --theme "$2" >/dev/null 2>&1 &
P=$!
sleep "${4:-3}"
W=$(target/winid $P) && screencapture -x -o -l "$W" "$3"
kill $P 2>/dev/null; wait $P 2>/dev/null || true
