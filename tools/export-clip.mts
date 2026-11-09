/*
 * Samples one of the site's motion clips with the site's own loaders
 * (life-os-cpp, frontend/src/pages/now/ani/motion.ts) and writes the result as
 * JSON: per frame, a local rotation per MMD bone and the センター offset, in
 * three.js's frame and MMD units, as the site's engine would apply them.
 *
 * node tools/export-clip.mts <bones.json> <names.json> <clip, e.g. mixamo/idle_happy or poses3/p1_04.vmd> <out.json> [name]
 *
 * The site's loaders work in the PMX's own (Japanese) bone names; the tracks
 * are written under the app's names from names.json (tools/pmx.py names).
 *
 * LIFE_OS_CPP points at the life-os-cpp checkout (its frontend's node_modules
 * gives three.js); ANI_BASE at the bucket folder of Ani.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

const FPS = 30;
const repo = process.env.LIFE_OS_CPP ?? join(homedir(), 'Public/github/life-os-cpp');
const base = process.env.ANI_BASE ?? 'https://s3.tarassov.me/life-os/life-os/wallpapers/ani';
const front = join(repo, 'frontend');

// three's FileLoader reports progress with the browser's ProgressEvent.
(globalThis as any).ProgressEvent ??= class extends Event {
  lengthComputable: boolean;
  loaded: number;
  total: number;
  constructor(type: string, init: { lengthComputable?: boolean; loaded?: number; total?: number } = {}) {
    super(type);
    this.lengthComputable = !!init.lengthComputable;
    this.loaded = init.loaded ?? 0;
    this.total = init.total ?? 0;
  }
};

const THREE = await import(join(front, 'node_modules/three/build/three.module.js'));
const motion = await import(join(front, 'src/pages/now/ani/motion.ts'));

const [bonesPath, namesPath, clipName, outPath, label] = process.argv.slice(2);
const app: Record<string, string> = JSON.parse(readFileSync(namesPath, 'utf8'));
type Bone = { name: string; parent: number; pos: [number, number, number] };
const bones: Bone[] = JSON.parse(readFileSync(bonesPath, 'utf8'));

// World bind positions and local ones (against the parent), three's frame.
const world = new Map(bones.map((b) => [b.name, new THREE.Vector3(...b.pos)]));
const local = new Map(
  bones.map((b) => {
    const p = new THREE.Vector3(...b.pos);
    if (b.parent >= 0) p.sub(new THREE.Vector3(...bones[b.parent].pos));
    return [b.name, p];
  }),
);

const url = `${base}/v2/motions/${clipName}`;
const clip = clipName.endsWith('.vmd')
  ? await motion.loadVmdClip(url, (n: string) => local.get(n)?.clone(), {
      skeleton: { bones: bones.map((b) => ({ name: b.name })) },
    })
  : await motion.loadClip(`${url}.vrma`, (n: string) => world.get(n)!.clone());

const frames = Math.max(1, Math.round(clip.duration * FPS));
let names: string[] = [];
const rotations: number[][] = [];
const offsets: number[][] = [];
for (let f = 0; f <= frames; f++) {
  const pose = clip.sample(Math.min(f / FPS, clip.duration));
  if (!names.length) names = [...pose.rotations.keys()];
  rotations.push(names.flatMap((n) => pose.rotations.get(n)!.toArray()));
  offsets.push(pose.offset.toArray());
}

// A pose held still (a one-frame VMD) needs one frame.
const still = rotations.every((r) => r.every((v, i) => v === rotations[0][i]))
  && offsets.every((o) => o.every((v, i) => v === offsets[0][i]));
if (still) {
  rotations.length = 1;
  offsets.length = 1;
}

writeFileSync(
  outPath,
  JSON.stringify({
    name: label ?? clipName,
    fps: FPS,
    duration: clip.duration,
    bones: names.map((n) => app[n] ?? n),
    rotations,
    offsets,
  }),
);
console.log(`${clipName}: ${names.length} bones, ${rotations.length} frames, ${clip.duration.toFixed(2)} s`);
