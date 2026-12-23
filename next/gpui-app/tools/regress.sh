#!/bin/sh
# regress.sh <out-dir> — every keyboard flow through the real socket; prints PASS/FAIL per flow.
# Per-flow settings go through `env` (a `VAR=x func` prefix would leak into later flows in sh).
cd "$(dirname "$0")"
OUT=$1
check() { name=$1; want=$2; shift 2; if "$@" | grep -q "$want"; then echo "PASS $name"; else echo "FAIL $name"; fi; }
check "pick + next + submit"          '"Redis"'      env FIX=0 ./e2e.sh $OUT 1 right 2 cmd+return sleep:7
check "something else + note"         'keep it reversible' env FIX=0 ./e2e.sh $OUT o "text:Use passkeys" escape n "text:keep it reversible" escape right 1 cmd+return sleep:7
check "multi-select"                  'Workspace name, Pick a template' env FIX=1 ./e2e.sh $OUT right 1 3 cmd+return sleep:7
check "send back with reason"         'cache is shared' env FIX=0 ./e2e.sh $OUT right 2 left cmd+shift+return "text:cache is shared" cmd+shift+return sleep:7
check "chat + apply suggestion"       'pt-osc'       env HUDDLE_FAKE_AGENT=1 FIX=2 ./e2e.sh $OUT / "text:which one" return sleep:3 a cmd+return sleep:7
check "two asks in flight"            'pt-osc'       env HUDDLE_FAKE_AGENT=1 FIX=2 ./e2e.sh $OUT / "text:first" return "text:second" return sleep:4 escape a cmd+return sleep:7
check "undo then resubmit"            '"Redis"'      env FIX=0 ./e2e.sh $OUT 1 cmd+return sleep:0.8 cmd+z right 2 cmd+return sleep:7
check "empty ⌘↵ blocked"              'pt-osc'       env FIX=2 ./e2e.sh $OUT cmd+return sleep:0.5 1 cmd+return sleep:7
check "keys live after send back esc" 'pt-osc'       env FIX=2 ./e2e.sh $OUT cmd+shift+return escape escape 1 cmd+return sleep:7
check "keys live after hiding chat"   'Maintenance'  env FIX=2 ./e2e.sh $OUT / cmd+backslash 2 cmd+return sleep:7
check "reason kept after closing UI"  'wrong premise' env FIX=0 ./e2e.sh $OUT cmd+shift+return "text:wrong premise" escape escape right 2 cmd+return sleep:7
