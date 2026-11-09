#!/bin/sh
# Samples the site's clips into Resources/Clips/*.json with the site's own
# loaders (needs the life-os-cpp checkout with its frontend's node_modules).
# The set is the site's (engine.ts, poses.ts): the greeting, the emotes, and
# the calm pool of poses she strikes on a plain day.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PMX=$ROOT/build/model/src/v2/Ani.pmx
OUT=$ROOT/Resources/Clips
[ -f "$PMX" ] || { echo "run tools/build-model.sh first"; exit 1; }
rm -rf "$OUT"
mkdir -p "$OUT"
python3 -I "$ROOT/tools/pmx.py" bones "$PMX" > "$ROOT/build/bones.json"
python3 -I "$ROOT/tools/pmx.py" names "$PMX" > "$ROOT/build/names.json"

clip() {
  node "$ROOT/tools/export-clip.mts" "$ROOT/build/bones.json" "$ROOT/build/names.json" \
    "$2" "$OUT/$1.json" "$1" 2>&1 | grep -v deprecated
}

clip greet VRMA_02
EMOTES="show:VRMA_01 peace:VRMA_03 spin:VRMA_05 pose:VRMA_06 shoot:VRMA_04 idle_happy:mixamo/idle_happy idle_cat:mixamo/idle_cat wave:mixamo/wave"
for e in $EMOTES; do clip "${e%%:*}" "${e#*:}"; done
CALM="p1_04 p1_05 p1_06 p1_12 p1_17 p3_01 p3_04 p3_08 p3_10 p5_01 p5_02 p5_05 p6_07 p6_08 p6_09 p6_10 p7_07 p7_09 p8_05 p9_01"
for p in $CALM; do clip "$p" "poses3/$p.vmd"; done
clip rurune_t2 poses2/rurune_t2.vmd

python3 -I - "$OUT" <<PY
import json, sys
emotes = [e.split(':')[0] for e in "$EMOTES".split()]
poses = "$CALM".split() + ['rurune_t2']
json.dump({'greet': 'greet', 'emotes': emotes, 'poses': poses}, open(sys.argv[1] + '/clips.json', 'w'), indent=1)
PY
du -sh "$OUT"
