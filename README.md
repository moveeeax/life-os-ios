# life-os-ios

Native iOS client for Life OS with Ani as the whole interface. Spike stage:
the model is shown in RealityKit and lives as on the site: an idle pose with
breath and weight shifts, now and then an emote or a pose over it, hair and
cloth on springs, a turn under a horizontal drag, a greeting on a tap.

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

## Names

The app knows no Japanese: `tools/pmx.py ident` gives every bone and morph
the model's own English name with the spaces dropped, letters, digits and '_'
only (上半身2 is UpperBody2, 左腕捩1 is ArmTwist1_L, まばたき is Blink,
P1-Skirt_0_0 is P1_Skirt_0_0). The conversion renames the bones, the vertex
groups and the shape keys; the clip export writes its tracks under the same
names; `App/Bones.swift` holds every name the code uses, checked against the
model at start. The PMX and VMD files in the bucket and the site keep the MMD
names.

## Conversion

- The body keeps its 676-joint skeleton and 71 morphs as USD blend shapes.
- The dress is outfit p1 plus the shared items, skinned to the body skeleton,
  the same split as `engine.ts` on the site.
- Materials are rebuilt as plain PBR with the base texture for the USD; in the
  app `App/Toon.swift` swaps them for a toon surface shader (`App/Toon.metal`).
- Lace made for the first model is fitted to the v2 skin at conversion
  (`hug_lace`, the site's hugLace).
- The dress is bound to the body skeleton by bone index, as the site does
  (four bones are named differently: tit_L is Breast_L, buttocks_L is Buttock_L).
- Skin deep under the bodice, corset or sleeves is cut away and the covered
  skin at its edge sunk 1.2 cm
  (`hide_covered_skin`): the v2 body is fuller than the one the dress was made
  for and came through it as the arms moved. The first model hid its own skin
  there the same way (BodySkin-Chest(Hide)).

## Clips

`tools/export-clip.mts` runs the site's own loaders (`motion.ts` in life-os-cpp)
in Node and samples a clip at 30 fps: a local rotation per MMD bone and the
Center offset. `App/Motion.swift` puts them on the skeleton: the joints keep
Blender's Z-up frame and their own rest orientations, so each rotation is turned
into that frame and wrapped in the rest rotations of the joint and its parent.
Like the site's engine it cancels the waist on WaistCancel_L/R, copies the legs to
the D bones and shares the twist on ArmTwist/WristTwist 1-3.

`tools/build-clips.sh` exports the site's set: the greeting, the eight emotes
and the calm pool of poses (`poses.ts`); a pose held still is stored as one
frame.

## Idle life

`App/Life.swift` ports the engine's frame in the site's own frame (MMD bones
at identity, bind positions from `Resources/rig.json`), with forward
kinematics over it: the weight from one leg to the other every 4-9 s, breath in
the chest and shoulders, the feet by two-bone IK to their LegIK targets, the
arms by two-bone IK to the skirt's flare and pushed out of the body's capsules
(`reach`), the head's sway, blinks and a soft smile. Every 8-20 s an emote or a
calm pose fades in over it, and while it plays she is grounded on her lowest
point (`ground`). Not ported: looking at a point, touch reactions, moods, the
night pool and yawns, the chest and seat jiggle.

## Springs and turning

`App/Springs.swift` ports the site's `springs.ts` with the group settings and
colliders of `engine.ts`: VRM-style spring bones for the bones that have a
physics rigid body in the body or the dress PMX (`tools/pmx.py rig` writes them
to `Resources/rig.json`), ties between neighbours on a skirt ring, front panels
following the thighs. It runs in the skeleton's frame turned by her yaw, so a
turn swings the hair and the drape.

A drag turns her as on the site: 0.012 rad a point with inertia, back to face
the screen 2.5 s after the last touch. The chest jiggle is not ported.

## Toon look

`App/Toon.metal` is an unlit surface shader: the texture's colour, a soft
two-tone shadow from the site's key light (warmer on skin), a thin cool rim from
its back light, and the PMX sphere map by the view-space normal (multiplied on
skin, added on eyes and cloth). The PMX toon ramp of the skin (`toon_skin.bmp`)
and the hair's sphere (`sphere_hair.bmp`) are not in the bucket, so the shadow
is drawn by the shader. An added sphere is kept at 45% on cloth: at full
strength the satin read as latex. Building the shader needs Xcode's Metal
toolchain (`xcodebuild -downloadComponent MetalToolchain`).

## Talking with her

`App/LifeOS.swift` signs in to Life OS as the site's page does: the session in
cookies from `POST /auth/login`, rotated by `/auth/refresh`, the csrf-token
cookie echoed in `X-CSRF-Token` on mutations; on a 401 the session is renewed,
or the login kept in the Keychain is used again. Ani's routes refuse API keys.

`App/Chat.swift` follows the site's chat: `POST /ani/messages` queues a turn,
`GET /ani/turns/{id}` is read every second for ten seconds, then every five,
until it ends. The reply is spoken with `GET /ani/turns/{id}/speech` (MP3);
`App/Voice.swift` plays it on AVAudioEngine and reads it for the lips as the
site's voice.ts does (loudness opens the jaw, the spectral centroid picks the
vowel A I U E O). A change her agent proposes is made only on a tap (`/confirm`,
`/cancel`). The `Chat` belongs to the shell (`shell.chat`), so her reply and
what she proposes outlive her screen: `App/Design/AniScreen.swift` draws her
standing in the middle, her state from last night's sleep on top, the reply in
a honey card under her with «Да» and «Не надо» beside each proposal, and the
field with dictation at the bottom. Closing the screen stops her voice; the
turn goes on.

## Screens

`App/Design` is design v3 in SwiftUI: the tokens and shared parts, the shell
with the tab capsule and the knob, and the screens (Today, Food, Body and
Money, the workout, the input sheet, Ani). `App/Data` feeds them from the Life
OS API. `TodayModel`, `FoodModel`, `MoneyModel` and `BodyModel` each have a
`phase`, a `reload()` and a `Snapshot` built by static functions from the
API's answers. `WorkoutModel` has a `phase` and a `reload()` too, with its
rows built from the session by a static function instead of a snapshot.
`SheetModel` (with `Parse` and `SheetSave`) is the input sheet: a `mode`, the
proposed `rows`, a `problem` and what was `saved`. `AniCues` turns the loaded
snapshots into what Ani has to say. `Link` reads through `AnswerStore`, a
SQLite file in Caches with every answer by path and query and when it came:
an answer younger than its path's `Freshness.maxAge` (two minutes for the
day, fifteen for the band's data, an hour for lists like accounts and
products, half an hour for the weather) is served without the server, an
older one is asked again and kept as the fallback without network, and two
reads of the same answer at once make one request. The server sends no ETag,
so every write it takes (from the outbox or straight from a screen, through
`LifeOS.onWrite`) marks old the answers it changes (`Freshness.touched`; a
confirmed action of Ani's marks all), and "Повторить" asks for everything
again. Its
`Outbox` sends writes in the background, in order, kept across launches;
each write carries an `Effect` the model lays over the next answer so a
reload never hides what is still on its way. `-demo 1` shows the example day
without network; `tools/shots.sh` takes every screen with it into
`docs/design/shots`, and `docs/design/handoff.md` says what is done and what
is open.
