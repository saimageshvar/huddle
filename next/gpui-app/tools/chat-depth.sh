#!/bin/sh
# chat-depth.sh <out-dir> [model] — real claude: long reply, stop mid-stream (⌘.), follow-up.
# With a bogus model the reply fails and we press Retry's path via the palette.
cd "$(dirname "$0")/.."
OUT=$1
export HUDDLE_HOME=/tmp/hn-gpui-chat
mkdir -p $HUDDLE_HOME
printf '{"model":"%s","effort":"low"}' "${2:-haiku}" > $HUDDLE_HOME/next-prefs.json
target/debug/huddle-gpui --empty --theme ${THEME:-dark} > $OUT/chat-app.out 2>&1 & P=$!
sleep 2.5
target/core/debug/huddle-send --socket $HUDDLE_HOME/next-gpui.sock 0 > $OUT/chat-send.out 2>&1 & Q=$!
sleep 1.5
k() { agent-desktop press --app huddle-gpui "$1" >/dev/null; }
t() { s=$1; i=0; while [ $i -lt ${#s} ]; do c=$(printf '%s' "$s" | cut -c$((i+1))); [ "$c" = " " ] && c=space; k "$c"; i=$((i+1)); done; }
W=$(target/winid $P)
k /; t "compare all three in a table then write a long typescript example"; k return
sleep ${WAIT:-14}; screencapture -x -o -l $W $OUT/chat-${2:-haiku}-streaming.png
k cmd+period; sleep 1; screencapture -x -o -l $W $OUT/chat-${2:-haiku}-stopped.png
t "one line please"; k return
sleep 20; screencapture -x -o -l $W $OUT/chat-${2:-haiku}-followup.png
pgrep -f "huddle \[Hdl\]" > $OUT/chat-agents.pids
kill $P $Q 2>/dev/null; sleep 1.5
echo "agents while running: $(wc -l < $OUT/chat-agents.pids); after quit: $(pgrep -f 'huddle \[Hdl\]' | wc -l)"
