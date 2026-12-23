#!/bin/sh
# run.sh [--live] [--theme light|dark] [--empty] — release build, then launch (demo mode by default).
set -e
cd "$(dirname "$0")"
cargo build --release
exec target/release/huddle-gpui "$@"
