# life-os-ios

Native iOS client for Life OS with Ani as the whole interface. Spike stage:
the model is shown in RealityKit and blinks, nothing else yet.

## Build

Needs Xcode with the iOS platform, Blender with the mmd_tools extension, XcodeGen.

```
./tools/build-model.sh   # PMX from the Life OS bucket -> Resources/Ani.usdz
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
