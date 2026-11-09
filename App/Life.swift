import Foundation
import simd

/// The site's bones in its own frame (Resources/rig.json, tools/pmx.py rig):
/// MMD bones rest at identity, world-aligned, at their bind positions, in
/// model units and three.js's frame. The idle pose is worked out here, as the
/// site's engine does, and handed to `Rig` like a clip's pose.
struct SiteSkeleton {
    let names: [String]
    let parents: [Int]
    let bind: [SIMD3<Float>]
    let index: [String: Int]

    init?(bundle: Bundle = .main) {
        struct File: Decodable {
            struct Bone: Decodable { let name: String; let parent: Int; let pos: [Float] }
            let bones: [Bone]
        }
        guard let url = bundle.url(forResource: "rig", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        names = file.bones.map(\.name)
        parents = file.bones.map(\.parent)
        bind = file.bones.map { SIMD3($0.pos[0], $0.pos[1], $0.pos[2]) }
        index = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func at(_ name: String) -> SIMD3<Float> { index[name].map { bind[$0] } ?? .zero }
}

/// Forward kinematics over a site pose, with the engine's own rules: the
/// waist cancelled on WaistCancel_L/R, the legs copied to their D bones.
struct Kinematics {
    let skeleton: SiteSkeleton
    var rotations: [String: simd_quatf] = [:]
    var center = SIMD3<Float>.zero
    private var wq: [simd_quatf?]
    private var wp: [SIMD3<Float>]

    init(_ skeleton: SiteSkeleton) {
        self.skeleton = skeleton
        wq = Array(repeating: nil, count: skeleton.names.count)
        wp = Array(repeating: .zero, count: skeleton.names.count)
    }

    mutating func invalidate() {
        for i in wq.indices { wq[i] = nil }
    }

    func local(_ name: String) -> simd_quatf {
        if Life.cancels.contains(name) {
            return (rotations[Bone.waist] ?? Life.identity).inverse
        }
        if let plain = Life.plainOf[name] {
            return rotations[plain] ?? Life.identity
        }
        return rotations[name] ?? Life.identity
    }

    mutating func at(_ name: String) -> SIMD3<Float> {
        guard let i = skeleton.index[name] else { return .zero }
        return world(i).p
    }

    mutating func rotation(_ name: String) -> simd_quatf {
        guard let i = skeleton.index[name] else { return Life.identity }
        return world(i).q
    }

    /// A point given in bind-pose model space, carried by a bone.
    mutating func onBone(_ name: String, _ p: SIMD3<Float>) -> SIMD3<Float> {
        at(name) + rotation(name).act(p - skeleton.at(name))
    }

    private mutating func world(_ i: Int) -> (q: simd_quatf, p: SIMD3<Float>) {
        if let q = wq[i] { return (q, wp[i]) }
        let p = skeleton.parents[i]
        var offset = skeleton.bind[i] - (p >= 0 ? skeleton.bind[p] : .zero)
        if skeleton.names[i] == Bone.center { offset += center }
        let parent = p >= 0 ? world(p) : (Life.identity, .zero)
        let q = parent.q * local(skeleton.names[i])
        let pos = parent.p + parent.q.act(offset)
        wq[i] = q
        wp[i] = pos
        return (q, pos)
    }
}

/// Her idle life, as the site's engine (life-os-cpp, engine.ts, frame and
/// direct): the weight from one leg to the other every 4-9 s with the hips
/// over the standing leg and the free foot eased forward by IK, breath in the
/// chest and shoulders, arms by two-bone IK to the skirt's flare and kept out
/// of the body, a head that sways, blinks and a soft smile. Now and then a clip
/// (an emote or a pose of the calm pool) fades in over it; while one plays she
/// is grounded on her lowest point.
@MainActor
final class Life {
    nonisolated static let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    nonisolated static let cancels: Set<String> = Set(Side.allCases.map(Bone.waistCancel))
    /// A skinned leg bone's plain one: LegD_L -> Leg_L.
    nonisolated static let plainOf: [String: String] = Dictionary(
        uniqueKeysWithValues: Bone.legChain.map { ($0.skinned, $0.plain) })

    private struct ArmAxes {
        let arm: SIMD3<Float>
        let flex: SIMD3<Float>
        let upper: Float
        let lower: Float
    }

    private struct Capsule {
        let a: (String, SIMD3<Float>)
        let b: (String, SIMD3<Float>)
        let r: Float
        var pa = SIMD3<Float>.zero
        var pb = SIMD3<Float>.zero
    }

    private struct Playing {
        let name: String
        let clip: Clip
        let t0: Double
        var w: Float = 0
    }

    private struct Index: Decodable {
        let greet: String
        let emotes: [String]
        let poses: [String]
    }

    private let skeleton: SiteSkeleton
    private var fk: Kinematics
    private var axes: [Side: ArmAxes] = [:]
    private var body: [Capsule]
    private let index: Index?
    private var clips: [String: Clip] = [:]

    private var now: Double = 0
    private var weight: Float = 1
    private var w: Float = 1
    private var nextShift: Double = 3
    private var blinkAt: Double = 2.5
    private var playing: Playing?
    private var next: Double = 6
    private var last = ""

    /// The clip playing now, if any.
    var current: String? { playing?.name }
    /// Her mouth while she speaks (Voice).
    var mouth = Voice.Mouth()

    init?() {
        guard let skeleton = SiteSkeleton() else { return nil }
        self.skeleton = skeleton
        fk = Kinematics(skeleton)
        index = Bundle.main.url(forResource: "clips", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Index.self, from: $0) }

        // Arm axes from the bind pose: the elbow flexes about forearm x forward.
        for side in Side.allCases {
            let s = skeleton.at(Bone.arm(side)), e = skeleton.at(Bone.elbow(side)), h = skeleton.at(Bone.wrist(side))
            axes[side] = ArmAxes(
                arm: simd_normalize(e - s),
                flex: simd_normalize(simd_cross(simd_normalize(h - e), [0, 0, 1])),
                upper: simd_distance(s, e),
                lower: simd_distance(e, h))
        }
        // The body as capsules for the arms (engine.ts, BODY).
        body = [
            Capsule(a: (Bone.legD(.left), [1.16, 12.65, -0.11]), b: (Bone.kneeD(.left), [0.91, 7.26, -0.13]), r: 1.2),
            Capsule(a: (Bone.legD(.right), [-1.16, 12.65, -0.11]), b: (Bone.kneeD(.right), [-0.91, 7.26, -0.13]), r: 1.2),
            Capsule(a: (Bone.kneeD(.left), [0.91, 7.26, -0.13]), b: (Bone.ankleD(.left), [0.79, 1.71, -0.68]), r: 0.8),
            Capsule(a: (Bone.kneeD(.right), [-0.91, 7.26, -0.13]), b: (Bone.ankleD(.right), [-0.79, 1.71, -0.68]), r: 0.8),
            Capsule(a: (Bone.lowerBody, [-1.0, 12.9, -0.15]), b: (Bone.lowerBody, [1.0, 12.9, -0.15]), r: 1.5),
            Capsule(a: (Bone.upperBody, [0, 14.3, 0]), b: (Bone.upperBody2, [0, 16.6, 0.1]), r: 1.35),
            Capsule(a: (Bone.upperBody2, [0, 16.6, 0.1]), b: (Bone.neck, [0, 18.2, -0.5]), r: 1.4),
        ]
    }

    /// The greeting (a tap), from 2.3 s in: it starts sitting on the floor.
    func greet() {
        start(index?.greet ?? "greet", from: 2.3)
    }

    /// The pose for this frame and the face's shapes.
    func step(_ dt: Double) -> (Pose, [String: Float]) {
        now += dt
        let t = now
        let dt = Float(min(dt, 0.05))
        direct()

        fk.rotations = [:]
        fk.center = .zero
        fk.invalidate()

        w += (weight - w) * min(1, dt * 2.5)
        let wgt = w
        let br = Float(sin(t * 1.5)) * 0.5 + 0.5

        // Hips over the standing leg, a little down.
        fk.center = [wgt * 0.4, -0.18 - abs(wgt) * 0.08, 0]
        pose(Bone.lowerBody, 0, 0, -wgt * 0.1)
        pose(Bone.upperBody, -0.012 * br, Float(sin(t * 0.33)) * 0.05, wgt * 0.06 + Float(sin(t * 0.5)) * 0.012)
        pose(Bone.upperBody2, -0.015 * br, 0, wgt * 0.025)
        for side in Side.allCases {
            let sg = side.sign
            pose(Bone.shoulder(side), 0, 0, sg * (0.035 * br + max(0, -sg * wgt) * 0.03))
        }

        // Feet through IK: the free foot slides a little forward and in.
        for side in Side.allCases {
            let sgn = side.sign
            let f = smooth(clamp01(sgn * -wgt))
            let target = skeleton.at(Bone.legIK(side)) + SIMD3(-sgn * 0.25 * f, 0.25 * f, 0.55 * f)
            solveLeg(side, target: target)
        }

        // Arms: the wrists to a point on the skirt's flare, kept out of the body.
        for i in body.indices {
            body[i].pa = fk.onBone(body[i].a.0, body[i].a.1)
            body[i].pb = fk.onBone(body[i].b.0, body[i].b.1)
        }
        let waist = fk.at(Bone.lowerBody)
        for side in Side.allCases {
            let sd = side.sign
            pose(Bone.wrist(side), 0, 0, sd * 0.08)
            let s = fk.at(Bone.arm(side))
            let bob = Float(sin(t * 0.9 + Double(sd))) * 0.05
            var target = waist + SIMD3(sd * 2.6, -1.3 + bob, 0.9)
            var pole = s + SIMD3(sd * 2, -2, -2.5)
            reach(side, s, &target, &pole)
        }

        // Head: a slow sway over the standing leg.
        pose(Bone.neck, 0, 0, -wgt * 0.03)
        // Speaking, the head nods a little with the stress of the words.
        pose(Bone.head, Float(sin(t * 0.7)) * 0.02 + mouth.open * 0.05, 0, Float(sin(t * 0.45)) * 0.05 - wgt * 0.04)

        // A blink every three to six seconds, a soft smile.
        let d = t - blinkAt
        var blink: Float = 0
        if d > 0 && d < 0.16 {
            blink = Float(sin(d / 0.16 * .pi))
        } else if d >= 0.16 {
            blinkAt = t + .random(in: 3...6)
        }
        let smile = 0.3 - mouth.open * 0.15
        let vowels = [mouth.a, mouth.i, mouth.u, mouth.e, mouth.o]
        var face: [String: Float] = [Shape.blink: blink, Shape.smileLeft: smile, Shape.smileRight: smile]
        for (name, w) in zip(Shape.vowels, vowels) { face[name] = w * 0.8 }

        applyClip(dt)
        ground()
        return (Pose(rotations: fk.rotations, offset: fk.center), face)
    }

    // MARK: Direction

    private func direct() {
        if now > nextShift {
            weight = -weight
            nextShift = now + .random(in: 4...9)
        }
        guard playing == nil, now > next, let index else { return }
        // Every other time or so a pose instead of a move.
        let pool = (Bool.random() ? index.poses : index.emotes).filter { $0 != last }
        guard let name = pool.randomElement() else { return }
        start(name, from: 0)
    }

    private func start(_ name: String, from: Double) {
        guard let clip = clips[name] ?? Clip.named(name) else {
            next = now + 10
            return
        }
        clips[name] = clip
        playing = Playing(name: name, clip: clip, t0: now - from)
        last = name
        next = .infinity
    }

    private func applyClip(_ dt: Float) {
        guard var play = playing else { return }
        let u = now - play.t0
        let length = play.clip.duration
        // In over about 0.5 s, out over the last 0.6 s.
        play.w += ((u < length - 0.6 ? 1 : 0) - play.w) * min(1, dt * 6)
        if u >= length {
            playing = nil
            next = now + .random(in: 8...20)
            return
        }
        playing = play
        let weight = smooth(clamp01(play.w))
        let p = play.clip.sample(min(u, length))
        for (name, q) in p.rotations {
            fk.rotations[name] = simd_slerp(fk.rotations[name] ?? Self.identity, q, weight)
        }
        // She keeps to her place: sideways steps of a clip are cut to a third.
        var off = p.offset
        off.x *= 0.3
        fk.center += (off - fk.center) * weight
        fk.invalidate()
    }

    // A clip may lift both feet off the floor or lay her down on it: while one
    // plays she is moved until her lowest point rests on the floor. Points:
    // the ankles and toes at their bind height; knees, seat, head, trunk,
    // elbows and wrists with a little flesh round them (model units).
    private static let contacts: [(String, Float?)] =
        [(Bone.head, 1.3), (Bone.upperBody, 1.5), (Bone.upperBody2, 1.5)]
        + Side.allCases.flatMap { s -> [(String, Float?)] in
            [(Bone.ankleD(s), nil), (Bone.toe(s), nil), (Bone.kneeD(s), 0.6), (Bone.buttock(s), 1.0),
             (Bone.elbow(s), 0.5), (Bone.wrist(s), 0.5)]
        }

    private func ground() {
        guard let play = playing, play.w > 0.001 else { return }
        let floor = min(skeleton.at(Bone.ankleD(.left)).y, skeleton.at(Bone.ankleD(.right)).y)
        var low = Float.infinity
        for (name, r) in Self.contacts where skeleton.index[name] != nil {
            let h = fk.at(name).y - (r ?? (skeleton.at(name).y - floor))
            low = min(low, h)
        }
        guard low.isFinite else { return }
        fk.center.y -= (low - floor) * smooth(clamp01(play.w))
        fk.invalidate()
    }

    // MARK: Limbs

    private func pose(_ name: String, _ x: Float, _ y: Float, _ z: Float) {
        // three.js Euler 'XYZ'.
        fk.rotations[name] = simd_quatf(angle: x, axis: [1, 0, 0])
            * simd_quatf(angle: y, axis: [0, 1, 0])
            * simd_quatf(angle: z, axis: [0, 0, 1])
        fk.invalidate()
    }

    /// Two-bone IK: `end` at t, the middle joint towards the pole p. bendDir is
    /// the bind direction the lower bone bends to (forward for an elbow, back
    /// for a knee). Sets the local rotations of upper and middle.
    private func twoBone(upper: String, middle: String, end: String,
                         s: SIMD3<Float>, t: SIMD3<Float>, p: SIMD3<Float>, bendDir: SIMD3<Float>) {
        let bu = skeleton.at(upper), bm = skeleton.at(middle), be = skeleton.at(end)
        let l1 = simd_distance(bu, bm), l2 = simd_distance(bm, be)
        let upperDir = simd_normalize(bm - bu)
        let flex = simd_normalize(simd_cross(simd_normalize(be - bm), bendDir))
        solve(upper: upper, middle: middle, s: s, t: t, p: p,
              l1: l1, l2: l2, upperDir: upperDir, flex: flex, bendDir: bendDir)
    }

    private func solve(upper: String, middle: String, s: SIMD3<Float>, t: SIMD3<Float>, p: SIMD3<Float>,
                       l1: Float, l2: Float, upperDir: SIMD3<Float>, flex: SIMD3<Float>, bendDir: SIMD3<Float>) {
        var d = t - s
        let dist = min(max(simd_length(d), abs(l1 - l2) + 0.01), l1 + l2 - 0.01)
        d = simd_normalize(d)
        // The middle joint by the law of cosines, bent towards the pole.
        let a = (l1 * l1 + dist * dist - l2 * l2) / (2 * dist)
        let h = sqrt(max(0, l1 * l1 - a * a))
        var pp = p - s
        pp -= d * simd_dot(pp, d)
        pp = simd_length(pp) > 1e-6 ? simd_normalize(pp) : SIMD3(0, 0, 1)
        let e = s + d * a + pp * h
        let tc = s + d * dist
        let u = simd_normalize(e - s)
        let f = simd_normalize(tc - e)
        // Upper: its bind axis onto u, then a turn about u so the bind bending
        // direction lies in the plane of the bend.
        let r1 = simd_quatf(from: upperDir, to: u)
        var b1 = r1.act(bendDir)
        b1 -= u * simd_dot(b1, u)
        var bend = f - u * simd_dot(f, u)
        var world = r1
        if simd_length(b1) > 1e-5 && simd_length(bend) > 1e-5 {
            b1 = simd_normalize(b1)
            bend = simd_normalize(bend)
            world = simd_quatf(from: b1, to: bend) * r1
        }
        let parent = fk.skeleton.index[upper].map { fk.skeleton.parents[$0] } ?? -1
        let parentRotation = parent >= 0 ? fk.rotation(fk.skeleton.names[parent]) : Self.identity
        fk.rotations[upper] = parentRotation.inverse * world
        fk.rotations[middle] = simd_quatf(angle: acos(min(max(simd_dot(u, f), -1), 1)), axis: flex)
        fk.invalidate()
    }

    private func solveLeg(_ side: Side, target: SIMD3<Float>) {
        let hip = fk.at(Bone.leg(side))
        twoBone(upper: Bone.leg(side), middle: Bone.knee(side), end: Bone.ankle(side),
                s: hip, t: target, p: hip + SIMD3(0, -5, 5), bendDir: [0, 0, -1])
        // The foot stays level, as the toe IK keeps it.
        fk.rotations[Bone.ankle(side)] = fk.rotation(Bone.knee(side)).inverse
        fk.invalidate()
    }

    private func solveArm(_ side: Side, _ s: SIMD3<Float>, _ t: SIMD3<Float>, _ p: SIMD3<Float>) {
        guard let ax = axes[side] else { return }
        fk.rotations[Bone.armTwist(side)] = nil
        solve(upper: Bone.arm(side), middle: Bone.elbow(side), s: s, t: t, p: p,
              l1: ax.upper, l2: ax.lower, upperDir: ax.arm, flex: ax.flex, bendDir: [0, 0, 1])
    }

    // Arm samples: from, to, share along, radius, how much a push at the wrist
    // moves this point.
    private static let samples: [((Side) -> String, (Side) -> String, Float, Float, Float)] = [
        (Bone.elbow, Bone.elbow, 0, 0.35, 0.3),
        (Bone.elbow, Bone.wrist, 0.5, 0.32, 0.6),
        (Bone.wrist, Bone.wrist, 0, 0.32, 1),
        (Bone.middle1, Bone.middle1, 0, 0.33, 1),
        (Bone.middle3Tip, Bone.middle3Tip, 0, 0.22, 1),
    ]

    /// IK to t, then out of the body: up to six pushes along its normal.
    private func reach(_ side: Side, _ s: SIMD3<Float>, _ t: inout SIMD3<Float>, _ p: inout SIMD3<Float>) {
        for _ in 0..<6 {
            solveArm(side, s, t, p)
            var worst: Float = 0
            var gain: Float = 1
            var push = SIMD3<Float>.zero
            for (a, b, u, rs, g) in Self.samples {
                let point = simd_mix(fk.at(a(side)), fk.at(b(side)), SIMD3(repeating: u))
                let (depth, normal) = inside(point, rs)
                if depth > worst {
                    worst = depth
                    gain = g
                    push = normal
                }
            }
            if worst < 0.02 { break }
            t += push * ((worst + 0.04) / gain)
            p += push * (worst + 0.04)
        }
    }

    /// Depth of a sphere inside the body and the outward normal.
    private func inside(_ p: SIMD3<Float>, _ rs: Float) -> (Float, SIMD3<Float>) {
        var best: Float = 0
        var normal = SIMD3<Float>.zero
        for c in body {
            let ab = c.pb - c.pa
            let tt = clamp01(simd_dot(p - c.pa, ab) / max(1e-6, simd_length_squared(ab)))
            let d = p - (c.pa + ab * tt)
            let depth = c.r + rs - simd_length(d)
            if depth > best {
                best = depth
                normal = simd_normalize(d)
            }
        }
        return (best, normal)
    }

    private func smooth(_ a: Float) -> Float { a * a * (3 - 2 * a) }
    private func clamp01(_ a: Float) -> Float { min(max(a, 0), 1) }
}
