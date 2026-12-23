#!/bin/sh
# depth.sh <out-dir> — 7 calls incl. one that expires in 20 s, in an 820x640 window: rail, narrow
# layout with the discussion, and the expiry path. Prints what each huddle-send received.
cd "$(dirname "$0")/.."
OUT=$1
export HUDDLE_HOME=/tmp/hn-gpui
mkdir -p $HUDDLE_HOME
python3 - "$OUT/expiring.json" <<'PY'
import json, sys, time
q = {'question': 'Rotate now or at the next deploy?', 'header': 'Timing', 'options': [
    {'label': 'Now', 'description': 'Invalidates sessions immediately.'},
    {'label': 'Next deploy', 'description': 'Tomorrow 10:00.'}]}
json.dump({'session_id': 'e1e2e3e4-exp', 'cwd': '/tmp/payments-svc', 'transcript_path': '', 'title': 'Rotate the signing keys',
           'branch': 'chore/keys', 'deadline': int(time.time()) + 20, 'hook_pid': 0, 'questions': [q]}, open(sys.argv[1], 'w'))
PY
: > $OUT/sends.out
target/debug/huddle-gpui --size 820x640 --theme ${THEME:-light} > $OUT/app.out 2>&1 & P=$!
sleep 2.5
for f in 0 1 2 1 $OUT/expiring.json; do target/core/debug/huddle-send --socket $HUDDLE_HOME/next-gpui.sock $f >> $OUT/sends.out 2>&1 & done
sleep 2
W=$(target/winid $P)
screencapture -x -o -l $W $OUT/d-narrow.png
agent-desktop press --app huddle-gpui cmd+backslash >/dev/null; sleep 0.5
screencapture -x -o -l $W $OUT/d-narrow-chat.png
sleep 22
agent-desktop press --app huddle-gpui cmd+8 >/dev/null; sleep 0.5
screencapture -x -o -l $W $OUT/d-expired.png
echo "--- huddle-send after expiry:"; cat $OUT/sends.out
kill $P; sleep 1
echo "--- after quit:"; cat $OUT/sends.out
