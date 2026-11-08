import RealityKit
import SwiftUI

/// The whole screen: Ani at full height, blinking and moving. A horizontal
/// drag turns her round, a tap switches to the next clip.
struct AniView: View {
    @State private var update: EventSubscription?
    @State private var player: Player?
    @State private var spin = Spin()
    @State private var status = "Loading Ani…"

    private static let clips = ["idle_happy", "p1_04"]

    var body: some View {
        ZStack(alignment: .bottom) {
            RealityView { content in
                content.camera = .virtual

                let camera = PerspectiveCamera()
                camera.camera.fieldOfViewInDegrees = 30
                camera.look(at: [0, 0.85, 0], from: [0, 0.95, 4.4], relativeTo: nil)
                content.add(camera)

                let light = DirectionalLight()
                light.light.intensity = 3000
                light.look(at: .zero, from: [1, 2, 2], relativeTo: nil)
                content.add(light)

                guard let ani = try? await Entity(named: "Ani") else {
                    status = "Ani.usdz not found: run tools/build-model.sh"
                    return
                }
                content.add(ani)
                Self.doubleSide(in: ani)
                Toon.apply(to: ani)

                guard let blink = Blink(in: ani) else {
                    status = "No blink morph (まばたき) on the mesh"
                    return
                }
                guard let rig = Rig(in: ani) else {
                    status = "No skeleton on the model"
                    return
                }
                guard let first = Clip.named(Self.clips[0]) else {
                    status = "No clip \(Self.clips[0]).json in the bundle"
                    return
                }
                let springs = Self.physical().flatMap { Springs(rig: rig, physical: $0) }
                let player = Player(rig: rig, springs: springs, clip: first)
                let spin = self.spin
                self.player = player
                status = springs == nil ? "No springs: Resources/rig.json missing" : ""
                update = content.subscribe(to: SceneEvents.Update.self) { event in
                    spin.step(event.deltaTime)
                    ani.orientation = simd_quatf(angle: spin.yaw, axis: [0, 1, 0])
                    blink.step(event.deltaTime)
                    player.step(event.deltaTime, yaw: spin.yaw)
                }
            }
            .background(Color(white: 0.92))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { spin.drag(to: $0.translation.width) }
                    .onEnded { _ in if spin.release() { next() } }
            )

            Text(status.isEmpty ? (player?.current ?? "") : status)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
        }
    }

    private func next() {
        guard let player,
              let i = Self.clips.firstIndex(of: player.current.split(separator: "/").last
                  .map { String($0).replacingOccurrences(of: ".vmd", with: "") } ?? "") else { return }
        if let clip = Clip.named(Self.clips[(i + 1) % Self.clips.count]) { player.play(clip) }
    }

    /// The skirts, frills and bows are single-sided in the PMX: once the springs
    /// swing them, their inner side faces the camera and vanishes. As on the
    /// site (engine.ts), they are drawn from both sides. USD names have '_'
    /// for '-' (P1_OutSkirt).
    private static func doubleSide(in root: Entity) {
        let pattern = /Skirt|BackBow|UnderPants|Socks.Lace/
        for model in Rig.models(in: root) {
            guard var component = model.model else { continue }
            component.materials = component.materials.map { material in
                guard let name = material.name, name.contains(pattern) else { return material }
                if var m = material as? PhysicallyBasedMaterial {
                    m.faceCulling = .none
                    return m
                }
                if var m = material as? ShaderGraphMaterial {
                    m.faceCulling = .none
                    return m
                }
                return material
            }
            model.model = component
        }
    }

    /// The bones with a rigid body in the PMX files (tools/pmx.py rig).
    private static func physical() -> Set<String>? {
        struct Rig: Decodable { let physical: [String] }
        guard let url = Bundle.main.url(forResource: "rig", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rig = try? JSONDecoder().decode(Rig.self, from: data) else { return nil }
        return Set(rig.physical)
    }
}

/// Her turn about the vertical, as on the site (engine.ts, spin): a drag turns
/// her 0.012 rad a point and leaves some inertia; 2.5 s after the last touch
/// she turns back to face the screen the short way round.
@MainActor
final class Spin {
    private(set) var yaw: Float = 0
    private var velocity: Float = 0
    private var last: CGFloat?
    private var moved: CGFloat = 0
    private var idle: TimeInterval = 0

    func drag(to x: CGFloat) {
        let dx = x - (last ?? x)
        if last == nil { velocity = 0; moved = 0 }
        last = x
        moved += abs(dx)
        yaw += Float(dx) * 0.012
        velocity = Float(dx) * 0.012
        idle = 0
    }

    /// Ends a drag; true when it was a tap (moved under 5 points).
    func release() -> Bool {
        last = nil
        idle = 0
        if moved < 5 { velocity = 0; return true }
        return false
    }

    func step(_ dt: TimeInterval) {
        guard last == nil else { return }
        yaw += velocity
        velocity *= Float(pow(0.04, dt))
        idle += dt
        if idle > 2.5 {
            yaw = atan2(sin(yaw), cos(yaw))
            yaw -= yaw * Float(min(1, dt * 2.2))
        }
    }
}

/// A blink every three to six seconds, 0.16 s long, as on the site
/// (life-os-cpp, frontend/src/pages/now/ani/engine.ts).
@MainActor
final class Blink {
    private let model: ModelEntity
    private let shape: BlendShapeWeightsSet.Index
    private let weight: Int
    private var clock: TimeInterval = 0
    private var next: TimeInterval = 2.5
    private let length: TimeInterval = 0.16

    init?(in root: Entity, morph: String = "まばたき") {
        for model in Rig.models(in: root) {
            guard let mesh = model.model?.mesh else { continue }
            var component = BlendShapeWeightsComponent(
                weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            let set = component.weightSet
            guard let shape = set.indices.first(where: { set[$0].weightNames.contains(morph) }),
                  let weight = set[shape].weightNames.firstIndex(of: morph) else { continue }
            component.weightSet[shape].weights[weight] = 0
            model.components.set(component)
            self.model = model
            self.shape = shape
            self.weight = weight
            return
        }
        return nil
    }

    func step(_ dt: TimeInterval) {
        clock += dt
        let d = clock - next
        var value: Float = 0
        if d > 0 && d < length {
            value = Float(sin(d / length * .pi))
        } else if d >= length {
            next = clock + .random(in: 3...6)
        }
        guard var component = model.components[BlendShapeWeightsComponent.self] else { return }
        component.weightSet[shape].weights[weight] = value
        model.components.set(component)
    }
}
