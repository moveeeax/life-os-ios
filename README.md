# life-os-ios

Native iOS client for Life OS with Ani as the whole interface. Spike stage:
the model is shown in RealityKit, blinks and plays the site's clips
(a tap switches between them).

## Build

Needs Xcode with the iOS platform, Blender with the mmd_tools extension, XcodeGen.

```
./tools/build-model.sh   # PMX from the Life OS bucket -> Resources/Ani.usdz
./tools/build-clips.sh   # the site's clips -> Resources/Clips/*.json
xcodegen generate
open LifeOS.xcodeproj
```

The model is not committed: `build-model.sh` fetches the body (`v2/Ani.pmx`)
and the dress (`clothes/Ani.pmx`) and converts them through Blender to USDZ.

## Conversion

- The body keeps its 676-joint skeleton and 71 morphs as USD blend shapes.
- The dress is outfit p1 plus the shared items, skinned to the body skeleton,
  the same split as `engine.ts` on the site.
- Materials are rebuilt as plain PBR with the base texture; the toon look is not
  ported yet.

## Clips

`tools/export-clip.mts` runs the site's own loaders (`motion.ts` in life-os-cpp)
in Node and samples a clip at 30 fps: a local rotation per MMD bone and the
センター offset. `App/Motion.swift` puts them on the skeleton: the joints keep
Blender's Z-up frame and their own rest orientations, so each rotation is turned
into that frame and wrapped in the rest rotations of the joint and its parent.
Like the site's engine it cancels the waist on 腰キャンセル, copies the legs to
the D bones and shares the twist on 腕捩/手捩 1-3. Leg IK, grounding and spring
bones are not ported yet.
