#!/bin/sh
# Downloads Ani's PMX body from the Life OS bucket and converts it to
# Resources/Ani.usdz. The model is not committed: it is fetched on build.
set -eu

BASE=${ANI_BASE:-https://s3.tarassov.me/life-os/life-os/wallpapers/ani}
BLENDER=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$ROOT/build/model
SRC=$WORK/src/v2
OUT=$WORK/out

rm -rf "$WORK"
mkdir -p "$SRC/textures" "$OUT"

curl -sf -o "$SRC/Ani.pmx" "$BASE/v2/Ani.pmx"
for t in $(python3 -I "$ROOT/tools/pmx.py" textures "$SRC/Ani.pmx"); do
  curl -sf -o "$SRC/$t" "$BASE/v2/$t" || echo "missing in bucket: $t"
done

# The dress comes from the first model, on the same skeleton.
CLOTHES=$WORK/src/clothes
mkdir -p "$CLOTHES"
curl -sf -o "$CLOTHES/Ani.pmx" "$BASE/clothes/Ani.pmx"
for t in $(python3 -I "$ROOT/tools/pmx.py" textures "$CLOTHES/Ani.pmx"); do
  mkdir -p "$CLOTHES/$(dirname "$t")"
  curl -sf -o "$CLOTHES/$t" "$BASE/clothes/$t" || echo "missing in bucket: clothes/$t"
done

"$BLENDER" -b --factory-startup --python-exit-code 1 \
  --python "$ROOT/tools/pmx2usd.py" -- "$SRC/Ani.pmx" "$OUT/Ani.usdc" "$CLOTHES/Ani.pmx"

cd "$OUT"
usdzip Ani.usdz Ani.usdc textures/*
usdchecker --arkit Ani.usdz
cp Ani.usdz "$ROOT/Resources/Ani.usdz"
echo "Resources/Ani.usdz ready"

# The bones the springs move (tools/pmx.py rig).
python3 -I "$ROOT/tools/pmx.py" rig "$SRC/Ani.pmx" "$CLOTHES/Ani.pmx" > "$ROOT/Resources/rig.json"

# Material parameters and sphere maps for the toon shader (App/Toon.swift).
python3 -I - "$SRC/Ani.pmx" "$CLOTHES/Ani.pmx" "$ROOT/Resources" <<'PY'
import json, os, shutil, subprocess, sys
body, clothes, res = sys.argv[1:4]
out = {}
for pmx in (body, clothes):
    root = os.path.dirname(pmx)
    mats = json.loads(subprocess.check_output(['python3', '-I', os.path.join(os.path.dirname(res), 'tools/pmx.py'), 'materials', pmx]))
    for m in mats:
        key = ''.join(c if c.isalnum() or c == '_' else '_' for c in m['name'])
        sphere = m['sphere']
        if sphere and os.path.exists(os.path.join(root, sphere)) and not sphere.endswith('.bmp'):
            os.makedirs(os.path.join(res, 'Spheres'), exist_ok=True)
            shutil.copy(os.path.join(root, sphere), os.path.join(res, 'Spheres', os.path.basename(sphere)))
            sphere = os.path.basename(sphere)
        else:
            sphere = None
        out.setdefault(key, {'sphere': sphere, 'sphereMode': m['sphereMode'] if sphere else 0,
                             'diffuse': m['diffuse'], 'ambient': m['ambient']})
json.dump(out, open(os.path.join(res, 'materials.json'), 'w'), ensure_ascii=False, indent=1)
print('materials.json:', len(out), 'materials,', sorted(os.listdir(os.path.join(res, 'Spheres'))))
PY
