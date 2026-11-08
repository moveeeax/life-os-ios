import Foundation
import RealityKit
import simd

/// A clip sampled by tools/export-clip.mts: per frame, a local rotation per MMD
/// bone (x, y, z, w) and the センター offset, in three.js's frame and MMD units.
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

/// Local rotations of MMD bones against an identity rest, and the センター offset.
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
    // Leg bones whose turn the skinned D bones copy (engine.ts: LEG).
    private static let legs = ["左足", "右足", "左ひざ", "右ひざ", "左足首", "右足首"]

    private struct Part {
        let model: ModelEntity
        let names: [String]
        let parents: [Int?]
        let rest: [Transform]
        let restWorld: [simd_quatf]
    }

    private var parts: [Part] = []

    init?(in root: Entity) {
        for model in Self.models(in: root) where !model.jointNames.isEmpty {
            let paths = model.jointNames
            let index = Dictionary(paths.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            let parents: [Int?] = paths.map { path in
                guard let cut = path.lastIndex(of: "/") else { return nil }
                return index[String(path[..<cut])]
            }
            let rest = model.jointTransforms
            var world = [simd_quatf?](repeating: nil, count: paths.count)
            func restWorld(_ i: Int) -> simd_quatf {
                if let q = world[i] { return q }
                let q = (parents[i].map(restWorld) ?? Self.identity) * rest[i].rotation
                world[i] = q
                return q
            }
            parts.append(Part(
                model: model,
                names: paths.map { String($0.split(separator: "/").last ?? "") },
                parents: parents,
                rest: rest,
                restWorld: paths.indices.map(restWorld)))
        }
        if parts.isEmpty { return nil }
    }

    func apply(_ pose: Pose) {
        var local = pose.rotations
        // 腰キャンセル: the legs keep their own turn whatever the waist does.
        if let waist = local["腰"] {
            local["腰キャンセル左"] = waist.inverse
            local["腰キャンセル右"] = waist.inverse
        }
        for leg in Self.legs { local[leg + "D"] = local[leg] }
        // Twist bones 腕捩1-3, 手捩1-3 take 0.25, 0.5, 0.75 of their parent twist.
        for side in ["左", "右"] {
            for twist in ["腕捩", "手捩"] {
                guard let q = local[side + twist] else { continue }
                for n in 1...3 {
                    local[side + twist + "\(n)"] = simd_slerp(Self.identity, q, Float(n) * 0.25)
                }
            }
        }

        for part in parts {
            var transforms = part.rest
            for i in transforms.indices {
                let parentRest = part.parents[i].map { part.restWorld[$0] } ?? Self.identity
                if let q = local[part.names[i]] {
                    let turn = Self.frame * q * Self.frame.inverse
                    transforms[i].rotation = parentRest.inverse * turn * part.restWorld[i]
                }
                if part.names[i] == "センター" {
                    transforms[i].translation += parentRest.inverse.act(Self.frame.act(pose.offset * Self.scale))
                }
            }
            part.model.jointTransforms = transforms
        }
    }

    static func models(in entity: Entity) -> [ModelEntity] {
        var found: [ModelEntity] = []
        if let model = entity as? ModelEntity, model.model != nil { found.append(model) }
        for child in entity.children { found += models(in: child) }
        return found
    }
}

/// Plays clips one after another with a short blend between them.
@MainActor
final class Player {
    private let rig: Rig
    private var clip: Clip
    private var time: Double = 0
    private var from: Pose?
    private var fade: Double = 0
    private let fadeLength = 0.5

    init(rig: Rig, clip: Clip) {
        self.rig = rig
        self.clip = clip
    }

    var current: String { clip.name }

    func play(_ next: Clip) {
        from = clip.sample(time)
        clip = next
        time = 0
        fade = 0
    }

    func step(_ dt: Double) {
        time += dt
        if time > clip.duration { time = time.truncatingRemainder(dividingBy: max(clip.duration, 0.001)) }
        var pose = clip.sample(time)
        if let start = from {
            fade += dt
            let w = Float(min(fade / fadeLength, 1))
            pose = start.blended(to: pose, w * w * (3 - 2 * w))
            if w >= 1 { from = nil }
        }
        rig.apply(pose)
    }
}
