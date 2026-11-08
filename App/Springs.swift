import Foundation
import RealityKit
import simd

/// Hair, skirt and ribbons as on the site (life-os-cpp,
/// frontend/src/pages/now/ani/springs.ts, settings from engine.ts): spring
/// bones in the manner of VRM. Every joint keeps a tail point that follows
/// inertia, a pull back to its rest direction, gravity and the wind, is pushed
/// out of the body's colliders and turns its bone to aim at it.
///
/// The simulation runs in the skeleton's frame (Z up, metres) turned by her
/// yaw, so a spin swings the hair. Site values are in model units and VRM
/// metres; `unit` and `Rig.scale` carry them over.
@MainActor
final class Springs {
    struct Settings {
        var stiffness: Float
        var gravity: Float
        var drag: Float
        var radius: Float
        var wind: Float
        var follow: Float = 0
    }

    // Site: 13.6 model units a metre for the VRM settings, then 0.08 m a unit.
    private static let unit: Float = 13.6 * Rig.scale
    private static let maxTurn: Float = 0.6
    private static let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    // Tested on PMX names (P1-Skirt_0_0), as on the site.
    private static let groups: [(name: String, test: (String) -> Bool, settings: Settings)] = [
        ("p1", { $0.hasPrefix("P1-Skirt") },
         Settings(stiffness: 0.6, gravity: 1.2, drag: 0.6, radius: 0.25, wind: 0.05, follow: 0.5)),
        ("p2", { $0.hasPrefix("P2-Skirt") },
         Settings(stiffness: 3, gravity: 0.2, drag: 0.7, radius: 0.1, wind: 0.03, follow: 0.8)),
        ("hair", { $0.hasPrefix("Hair") },
         Settings(stiffness: 0.9, gravity: 0.6, drag: 0.55, radius: 0.3, wind: 0.12)),
        ("ribbons", { $0.range(of: "bow|Bow|petal|rope|zip|Lace", options: .regularExpression) != nil },
         Settings(stiffness: 0.4, gravity: 1.0, drag: 0.55, radius: 0.12, wind: 0.15)),
    ]

    // Colliders: joint, optional second joint for a capsule, radius in model units.
    private static let colliderSpecs: [(String, String?, Float)] = [
        ("下半身", nil, 1.5),
        ("Buttock_L", nil, 1.2),
        ("Buttock_R", nil, 1.2),
        ("左足D", "左ひざD", 1.15),
        ("右足D", "右ひざD", 1.15),
        ("左ひざD", "左足首D", 0.7),
        ("右ひざD", "右足首D", 0.7),
        ("上半身", "首", 1.5),
        ("左腕", "左ひじ", 0.45),
        ("右腕", "右ひじ", 0.45),
        ("左ひじ", "左手首", 0.38),
        ("右ひじ", "右手首", 0.38),
        ("左手首", "左中指１", 0.45),
        ("右手首", "右中指１", 0.45),
        ("頭", nil, 1.4),
    ]
    // The skull sits behind the face, so the fringe is not pushed over it.
    private static let headUp = Rig.toSkeleton(SIMD3(0, 1.2, -0.35)) * Rig.scale

    private struct Collider {
        var a: SIMD3<Float>
        var b: SIMD3<Float>?
        var r: Float
    }

    private final class Joint {
        let index: Int
        let name: String
        let parent: Int
        let depth: Int
        let group: String
        let s: Settings
        let initQ: simd_quatf
        let axis: SIMD3<Float>
        let tailLocal: SIMD3<Float>
        let length: Float
        var slack: [Int: Float] = [:]
        var lead: [(leg: Int, w: Float)] = []
        var head = SIMD3<Float>.zero
        var next = SIMD3<Float>.zero
        var pq = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var cur = SIMD3<Float>.zero
        var prev = SIMD3<Float>.zero

        init(index: Int, name: String, parent: Int, depth: Int, group: String, s: Settings,
             initQ: simd_quatf, tailLocal: SIMD3<Float>) {
            self.index = index
            self.name = name
            self.parent = parent
            self.depth = depth
            self.group = group
            self.s = s
            self.initQ = initQ
            self.tailLocal = tailLocal
            self.axis = simd_normalize(tailLocal)
            self.length = simd_length(tailLocal)
        }
    }

    private struct Link {
        let a: Joint
        let b: Joint
        let rest: Float
        var cut = false
    }

    private struct Leg {
        let thigh: Int
        let hips: Int
        let a: SIMD3<Float>
        let b: SIMD3<Float>
        let r: Float
        var rel0 = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    }

    private let rig: Rig
    private var joints: [Joint] = []
    private var levels: [Int] = []
    private var links: [Link] = []
    private var legs: [Leg] = []
    private let colliderJoints: [(Int, Int?, Float)]
    private let head: Int?
    private var colliders: [Collider] = []
    /// Groups not simulated: the outfit not worn.
    var off: Set<String> = ["p2"]

    // World transforms of the joints for the current locals, filled on demand.
    private var locals: [Transform] = []
    private var yaw = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    private var wq: [simd_quatf?] = []
    private var wp: [SIMD3<Float>] = []

    init?(rig: Rig, physical: Set<String>) {
        self.rig = rig
        // The PMX name of each joint, where the PMX lists it.
        var pmx = rig.names
        for name in physical { if let i = rig.joint(name) { pmx[i] = name } }
        let names = pmx
        var children = [[Int]](repeating: [], count: names.count)
        for (i, p) in rig.parents.enumerated() {
            if let p { children[p].append(i) }
        }
        func depth(_ i: Int) -> Int { rig.parents[i].map { depth($0) + 1 } ?? 0 }

        let moving = Set(physical.compactMap { rig.joint($0) })
        for (i, name) in names.enumerated() where moving.contains(i) {
            guard let parent = rig.parents[i],
                  let group = Self.groups.first(where: { $0.test(name) }) else { continue }
            // The tail is the first real child; a leaf gets a virtual one along
            // its own segment. mmd_tools' helper joints are not children here.
            let child = children[i].first { !rig.names[$0].hasPrefix("_") }
            let tail = child.map { rig.rest[$0].translation } ?? rig.rest[i].translation * 0.6
            guard simd_length(tail) > 1e-6 else { continue }
            joints.append(Joint(index: i, name: name, parent: parent, depth: depth(i), group: group.name,
                                s: group.settings, initQ: rig.rest[i].rotation, tailLocal: tail))
        }
        if joints.isEmpty { return nil }
        joints.sort { $0.depth < $1.depth }
        levels = Array(Set(joints.map(\.depth))).sorted()

        colliderJoints = Self.colliderSpecs.compactMap { a, b, r in
            guard let ia = rig.joint(a) else { return nil }
            return (ia, b.flatMap { rig.joint($0) }, r * Rig.scale)
        }
        head = rig.joint("頭")

        // Calibrate in the bind pose, unturned.
        begin(locals: rig.rest, yaw: 0)
        reset()
        placeColliders()
        for j in joints {
            for (c, collider) in colliders.enumerated() {
                let depth = collider.r + j.s.radius * Rig.scale - simd_distance(j.cur, nearest(collider, j.cur))
                if depth > 0 { j.slack[c] = depth + 0.02 * Rig.scale }
            }
        }
        makeLinks()
        makeLeads()
    }

    // MARK: Setup

    /// Neighbours on a skirt ring are tied at their bind distance, so a leg
    /// cannot push two chains apart; a ring that is not closed loses the tie
    /// that spans the gap.
    private func makeLinks() {
        let ring = /^(.+Skirt)_(\d+)_(\d+)$/
        var byKey: [String: Joint] = [:]
        for j in joints {
            if let m = j.name.wholeMatch(of: ring) {
                byKey["\(m.1)|\(m.2)|\(m.3)"] = j
            }
        }
        for j in joints {
            guard let m = j.name.wholeMatch(of: ring), let around = Int(m.3) else { continue }
            let count = byKey.keys.filter { $0.hasPrefix("\(m.1)|\(m.2)|") }.count
            if let n = byKey["\(m.1)|\(m.2)|\((around + 1) % count)"] {
                links.append(Link(a: j, b: n, rest: simd_distance(j.cur, n.cur)))
            }
        }
        for group in Set(links.map(\.a.group)) {
            let rests = links.filter { $0.a.group == group }.map(\.rest).sorted()
            let median = rests[rests.count / 2]
            for i in links.indices where links[i].a.group == group && links[i].rest > median * 2.2 {
                links[i].cut = true
            }
        }
    }

    /// A front skirt panel near a thigh turns its rest direction with that
    /// thigh, so a leg swinging forward carries the panel instead of slitting it.
    private func makeLeads() {
        guard let hips = rig.joint("下半身"),
              let left = rig.joint("左足D"), let right = rig.joint("右足D") else { return }
        legs = [
            Leg(thigh: left, hips: hips, a: [1.16, 12.65, -0.11], b: [0.91, 7.26, -0.13], r: 1.15),
            Leg(thigh: right, hips: hips, a: [-1.16, 12.65, -0.11], b: [-0.91, 7.26, -0.13], r: 1.15),
        ]
        for l in legs.indices {
            legs[l].rel0 = (world(legs[l].hips).q.inverse * world(legs[l].thigh).q).inverse
        }
        for j in joints where j.s.follow > 0 {
            // The tail in the site's model space and units.
            let p = Rig.toSite(j.cur) / Rig.scale
            for (l, leg) in legs.enumerated() {
                let d = simd_distance(p, nearest(Collider(a: leg.a, b: leg.b, r: leg.r), p)) - leg.r
                let front = clamp((p.z + 0.4) / 0.8)
                let over = sign(p.x) == sign(leg.a.x) ? clamp((abs(p.x) - 0.35) / 0.6) : 0
                let w = j.s.follow * front * over * clamp(1 - (d - 0.3) / 1.5)
                if w > 0.02 { j.lead.append((l, w)) }
            }
        }
    }

    // MARK: Step

    /// Moves the spring joints in `locals` for this frame.
    func update(_ locals: inout [Transform], yaw angle: Float, dt: Double, time: Double) {
        let dt = Float(min(dt, 1.0 / 30))
        begin(locals: locals, yaw: angle)
        placeColliders()
        for l in legs.indices {
            let h = world(legs[l].hips).q, t = world(legs[l].thigh).q
            legs[l].turn = h * (h.inverse * t * legs[l].rel0) * h.inverse
        }
        // The site's breeze (world x and z), here in the skeleton's frame.
        let t = Float(time)
        let wind = Rig.toSkeleton(SIMD3(sin(t * 0.7) * 0.6 + sin(t * 1.9) * 0.3, 0, sin(t * 0.5) * 0.4))

        for d in levels {
            let level = joints.filter { $0.depth == d && !off.contains($0.group) }
            for j in level { predict(j, dt: dt, wind: wind) }
            for _ in 0..<3 {
                for l in links where l.a.depth == d && !l.cut && !off.contains(l.a.group) {
                    var v = l.b.next - l.a.next
                    let len = simd_length(v)
                    let max = l.rest * 1.06
                    if len <= max || len < 1e-6 { continue }
                    v *= (len - max) / len * 0.5
                    l.a.next += v
                    l.b.next -= v
                }
            }
            for j in level { commit(j) }
            invalidate()
        }
        locals = self.locals
    }

    private func predict(_ j: Joint, dt: Float, wind: SIMD3<Float>) {
        let s = j.s
        placeHead(j)
        var next = j.cur + (j.cur - j.prev) * (1 - s.drag)
        var a = j.pq.act(j.axis)
        if !j.lead.isEmpty { a = mixTurns(j.lead).act(a) }
        next += a * (s.stiffness * dt * Self.unit)
        next += SIMD3(0, 0, -s.gravity * dt * Self.unit)
        next += wind * (s.wind * dt * Self.unit)
        next = j.head + simd_normalize(next - j.head) * j.length
        let radius = s.radius * Rig.scale
        for (c, collider) in colliders.enumerated() {
            let r = collider.r + radius - (j.slack[c] ?? 0)
            let b = nearest(collider, next)
            let d = next - b
            let len = simd_length(d)
            if len < r && len > 1e-6 {
                next = b + d * (r / len)
                next = j.head + simd_normalize(next - j.head) * j.length
            }
        }
        j.next = next
    }

    private func commit(_ j: Joint) {
        let next = j.head + simd_normalize(j.next - j.head) * j.length
        j.prev = j.cur
        j.cur = next
        let to = simd_normalize(j.pq.inverse.act(next - j.head))
        locals[j.index].rotation = j.initQ * simd_quatf(from: j.axis, to: to)
    }

    private func placeHead(_ j: Joint) {
        let p = world(j.parent)
        j.head = p.p + p.q.act(locals[j.index].translation)
        j.pq = p.q * j.initQ
    }

    private func reset() {
        for j in joints {
            placeHead(j)
            j.cur = j.head + j.pq.act(j.tailLocal)
            j.prev = j.cur
        }
    }

    private func mixTurns(_ lead: [(leg: Int, w: Float)]) -> simd_quatf {
        var sum: Float = 0, top: Float = 0
        var m = Self.identity
        for (l, w) in lead {
            sum += w
            top = max(top, w)
            m = simd_slerp(m, legs[l].turn, w / sum)
        }
        let angle = 2 * acos(min(1, abs(m.real)))
        guard angle > 1e-4 else { return m }
        let axis = simd_normalize(m.imag) * (m.real < 0 ? -1 : 1)
        return simd_quatf(angle: min(angle, Self.maxTurn) * top, axis: axis)
    }

    // MARK: Colliders and world transforms

    private func placeColliders() {
        colliders = colliderJoints.map { a, b, r in
            var c = Collider(a: world(a).p, b: b.map { world($0).p }, r: r)
            if a == head { c.a += yaw.act(Self.headUp) }
            return c
        }
    }

    private func nearest(_ c: Collider, _ p: SIMD3<Float>) -> SIMD3<Float> {
        guard let b = c.b else { return c.a }
        let ab = b - c.a
        let t = min(max(simd_dot(p - c.a, ab) / simd_length_squared(ab), 0), 1)
        return c.a + ab * t
    }

    private func begin(locals: [Transform], yaw angle: Float) {
        self.locals = locals
        yaw = simd_quatf(angle: angle, axis: [0, 0, 1])
        wq = [simd_quatf?](repeating: nil, count: locals.count)
        wp = [SIMD3<Float>](repeating: .zero, count: locals.count)
    }

    private func invalidate() {
        for i in wq.indices { wq[i] = nil }
    }

    private func world(_ i: Int) -> (q: simd_quatf, p: SIMD3<Float>) {
        if let q = wq[i] { return (q, wp[i]) }
        let local = locals[i]
        let parent = rig.parents[i].map(world) ?? (yaw, .zero)
        let q = parent.q * local.rotation
        let p = parent.p + parent.q.act(local.translation)
        wq[i] = q
        wp[i] = p
        return (q, p)
    }

    private func clamp(_ x: Float) -> Float { min(max(x, 0), 1) }
}
