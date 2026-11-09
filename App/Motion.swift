import Foundation
import RealityKit
import simd

/// A clip sampled by tools/export-clip.mts: per frame, a local rotation per MMD
/// bone (x, y, z, w) and the Center offset, in three.js's frame and MMD units.
struct Clip: Decodable {
    let name: String
    let fps: Double
    let duration: Double
    let bones: [String]
    let rotations: [[Float]]
    let offsets: [[Float]]

    static func named(_ name: String) -> Clip? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Clip.self, from: data)
    }

    /// The pose at t, the nearest two frames blended.
    func sample(_ t: Double) -> Pose {
        let x = min(max(t, 0), duration) * fps
        let a = min(Int(x), rotations.count - 1)
        let b = min(a + 1, rotations.count - 1)
        let f = Float(x - Double(a))
        var pose = Pose()
        for (i, bone) in bones.enumerated() {
            let qa = quat(rotations[a], i), qb = quat(rotations[b], i)
            pose.rotations[bone] = simd_slerp(qa, qb, f)
        }
        let oa = SIMD3(offsets[a][0], offsets[a][1], offsets[a][2])
        let ob = SIMD3(offsets[b][0], offsets[b][1], offsets[b][2])
        pose.offset = oa + (ob - oa) * f
        return pose
    }

    private func quat(_ row: [Float], _ i: Int) -> simd_quatf {
        simd_quatf(ix: row[i * 4], iy: row[i * 4 + 1], iz: row[i * 4 + 2], r: row[i * 4 + 3])
    }
}

/// Local rotations of MMD bones against an identity rest, and the Center offset.
struct Pose {
    var rotations: [String: simd_quatf] = [:]
    var offset: SIMD3<Float> = .zero

    func blended(to other: Pose, _ w: Float) -> Pose {
        var out = Pose()
        for name in Set(rotations.keys).union(other.rotations.keys) {
            let a = rotations[name] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            let b = other.rotations[name] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            out.rotations[name] = simd_slerp(a, b, w)
        }
        out.offset = offset + (other.offset - offset) * w
        return out
    }
}

/// Puts a site pose on the converted skeleton.
///
/// On the site every MMD bone rests at identity, world-aligned; after Blender
/// each joint has its own rest orientation. With R the rest rotation of a joint
/// in skeleton space and F the turn from three's frame to the skeleton's, a site
/// rotation L lands as R(parent)⁻¹ · F L F⁻¹ · R(joint).
@MainActor
final class Rig {
    /// MMD units to metres: tools/pmx2usd.py imports at 0.08.
    static let scale: Float = 0.08
    private static let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    // The joints keep Blender's Z-up frame (the export turns only the root):
    // three's (x, y, z) is the skeleton's (x, -z, y), a quarter turn about x.
    private static let frame = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])

    static func toSkeleton(_ v: SIMD3<Float>) -> SIMD3<Float> { frame.act(v) }
    static func toSite(_ v: SIMD3<Float>) -> SIMD3<Float> { frame.inverse.act(v) }

    let model: ModelEntity
    /// Joint names without their paths (the app's names, Bones.swift), their
    /// parents and their rest transforms.
    let names: [String]
    let parents: [Int?]
    let rest: [Transform]
    private let index: [String: Int]
    private let restWorld: [simd_quatf]

    init?(in root: Entity) {
        guard let model = Self.models(in: root).first(where: { !$0.jointNames.isEmpty }) else { return nil }
        let paths = model.jointNames
        let byPath = Dictionary(paths.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let parents: [Int?] = paths.map { path in
            guard let cut = path.lastIndex(of: "/") else { return nil }
            return byPath[String(path[..<cut])]
        }
        let rest = model.jointTransforms
        var world = [simd_quatf?](repeating: nil, count: paths.count)
        func restWorld(_ i: Int) -> simd_quatf {
            if let q = world[i] { return q }
            let q = (parents[i].map(restWorld) ?? Self.identity) * rest[i].rotation
            world[i] = q
            return q
        }
        self.model = model
        self.names = paths.map { String($0.split(separator: "/").last ?? "") }
        self.parents = parents
        self.rest = rest
        self.index = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        self.restWorld = paths.indices.map(restWorld)
    }

    /// The joint of a bone.
    func joint(_ name: String) -> Int? { index[name] }

    /// The joints' local transforms for a site pose.
    func locals(for pose: Pose) -> [Transform] {
        var local = pose.rotations
        // The waist's cancels: the legs keep their own turn whatever the waist does.
        if let waist = local[Bone.waist] {
            for side in Side.allCases { local[Bone.waistCancel(side)] = waist.inverse }
        }
        // The skin hangs on the D copies of the leg chain (engine.ts: LEG).
        for (plain, skinned) in Bone.legChain { local[skinned] = local[plain] }
        // Twist bones 1-3 take 0.25, 0.5, 0.75 of their plain twist.
        for side in Side.allCases {
            for twist in [Bone.armTwist, Bone.wristTwist] {
                guard let q = local[twist(side, nil)] else { continue }
                for n in 1...3 {
                    local[twist(side, n)] = simd_slerp(Self.identity, q, Float(n) * 0.25)
                }
            }
        }

        var transforms = rest
        var byJoint = [simd_quatf?](repeating: nil, count: rest.count)
        for (name, q) in local { if let i = joint(name) { byJoint[i] = q } }
        for i in transforms.indices {
            let parentRest = parents[i].map { restWorld[$0] } ?? Self.identity
            if let q = byJoint[i] {
                let turn = Self.frame * q * Self.frame.inverse
                transforms[i].rotation = parentRest.inverse * turn * restWorld[i]
            }
            if names[i] == Bone.center {
                transforms[i].translation += parentRest.inverse.act(Self.toSkeleton(pose.offset * Self.scale))
            }
        }
        return transforms
    }

    static func models(in entity: Entity) -> [ModelEntity] {
        var found: [ModelEntity] = []
        if let model = entity as? ModelEntity, model.model != nil { found.append(model) }
        for child in entity.children { found += models(in: child) }
        return found
    }
}

/// Each frame: her idle life (and the clip over it) as a site pose, put on
/// the skeleton; then the springs move hair and cloth on the finished pose.
@MainActor
final class Player {
    private let rig: Rig
    private let springs: Springs?
    private let life: Life
    private let face: Face?
    private let voice: Voice?
    private var clock: Double = 0

    init(rig: Rig, springs: Springs?, life: Life, face: Face?, voice: Voice?) {
        self.rig = rig
        self.springs = springs
        self.life = life
        self.face = face
        self.voice = voice
    }

    var current: String? { life.current }

    func greet() { life.greet() }

    func step(_ dt: Double, yaw: Float) {
        clock += dt
        if let voice { life.mouth = voice.read(Float(min(dt, 0.05))) }
        let (pose, shapes) = life.step(dt)
        var locals = rig.locals(for: pose)
        springs?.update(&locals, yaw: yaw, dt: dt, time: clock)
        rig.model.jointTransforms = locals
        face?.set(shapes)
    }
}
