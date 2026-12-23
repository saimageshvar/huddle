#!/bin/sh
# Builds and runs the tests: ./test.sh [name ...] [--live]. HUDDLE_SHOTS=<dir> also writes a picture of each lab.
set -e
cd "$(dirname "$0")"
B=.build-tests; mkdir -p $B
sh features.sh > $B/features.swift
{ echo "let allTests: [(String, () -> Void)] = ["
  for f in Tests/CoreTests.swift Tests/Features/*Tests.swift; do [ -e "$f" ] && n=$(basename "$f" Tests.swift) && echo "    (\"$n\", test$n),"; done
  echo "]"; } > $B/list.swift
swiftc -parse-as-library -suppress-warnings -Onone -D TESTING -j 8 Shared/Wire.swift App/*.swift $(ls App/Features/*.swift 2>/dev/null) $B/features.swift \
  Tests/*.swift $(ls Tests/Features/*.swift 2>/dev/null) $B/list.swift -o $B/huddle-tests

names=""; live=""
for a in "$@"; do case $a in --live) live=--live;; *) names="$names $a";; esac; done
[ -n "$names" ] || names=$(sed -n 's/^    ("\([A-Za-z0-9]*\)".*/\1/p' $B/list.swift)
H=$(mktemp -d); trap 'rm -r "$H"' EXIT
export H B live HUDDLE_SILENT=1
# Each test is its own process with its own home, so they run side by side.
echo $names | tr ' ' '\n' | xargs -P 6 -I{} sh -c 'mkdir -p "$H/{}" && HUDDLE_HOME="$H/{}" $B/huddle-tests {} $live'
