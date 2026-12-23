#!/bin/sh
# shots.sh <out-dir> — every preset state in light and dark.
cd "$(dirname "$0")/.."
mkdir -p "$1"
for st in idle single preview multi chat palette review sendback; do
  for th in light dark; do tools/shot.sh $st $th "$1/$st-$th.png" $([ $st = chat ] && echo 5 || echo 2.5); done
done
ls "$1" | wc -l
