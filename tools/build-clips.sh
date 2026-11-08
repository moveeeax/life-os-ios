#!/bin/sh
# Samples the site's clips into Resources/Clips/*.json with the site's own
# loaders (needs the life-os-cpp checkout with its frontend's node_modules).
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PMX=$ROOT/build/model/src/v2/Ani.pmx
[ -f "$PMX" ] || { echo "run tools/build-model.sh first"; exit 1; }
mkdir -p "$ROOT/Resources/Clips"
python3 -I "$ROOT/tools/pmx.py" bones "$PMX" > "$ROOT/build/bones.json"
for clip in mixamo/idle_happy poses3/p1_04.vmd; do
  name=$(basename "$clip" .vmd)
  node "$ROOT/tools/export-clip.mts" "$ROOT/build/bones.json" "$clip" "$ROOT/Resources/Clips/$name.json"
done
