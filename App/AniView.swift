import RealityKit
import SwiftUI

/// The whole screen: Ani at full height, living as on the site, and the talk
/// with her over it (ChatView). A horizontal drag turns her round, a tap greets.
struct AniView: View {
    /// False when the talk is drawn by the screen around her (AniScreen).
    var talks = true
    @State private var update: EventSubscription?
    @State private var player: Player?
    @State private var spin = Spin()
    @State private var chat = Chat()
    @State private var status = "Loading Ani…"

    var body: some View {
        ZStack {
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

                let face = Face(in: ani)
                guard let rig = Rig(in: ani) else {
                    status = "No skeleton on the model"
                    return
                }
                // Every name the code asks for, against the model (Bones.swift).
                let missing = Bone.required.filter { rig.joint($0) == nil }
                    + Shape.required.filter { !(face?.has($0) ?? false) }
                guard missing.isEmpty else {
                    status = "Not in the model: " + missing.joined(separator: ", ")
                    return
                }
                guard let life = Life() else {
                    status = "No skeleton data: Resources/rig.json missing"
                    return
                }
                let springs = Self.physical().flatMap { Springs(rig: rig, physical: $0) }
                let player = Player(rig: rig, springs: springs, life: life, face: face, voice: chat.voice)
                let spin = self.spin
                self.player = player
                status = springs == nil ? "No springs: Resources/rig.json missing" : ""
                update = content.subscribe(to: SceneEvents.Update.self) { event in
                    spin.step(event.deltaTime)
                    ani.orientation = simd_quatf(angle: spin.yaw, axis: [0, 1, 0])
                    player.step(event.deltaTime, yaw: spin.yaw)
                }
            }
            .background(Color(white: 0.92))
            .ignoresSafeArea()
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { spin.drag(to: $0.translation.width) }
                    .onEnded { _ in
                        if spin.release() {
                            hideKeyboard()
                            player?.greet()
                        }
                    }
            )

            if talks { ChatView(chat: chat) }

            if !status.isEmpty {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 8)
            }
        }
        .task { if talks { await chat.start() } }
    }

    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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

/// The face's blend shapes by name (Blink, mouthSmileLeft...), on the mesh
/// that has them.
@MainActor
final class Face {
    private let model: ModelEntity
    private let shape: BlendShapeWeightsSet.Index
    private let weights: [String: Int]

    init?(in root: Entity) {
        for model in Rig.models(in: root) {
            guard let mesh = model.model?.mesh else { continue }
            let component = BlendShapeWeightsComponent(
                weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            let set = component.weightSet
            guard let shape = set.indices.first(where: { set[$0].weightNames.contains(Shape.blink) }) else { continue }
            model.components.set(component)
            self.model = model
            self.shape = shape
            weights = Dictionary(set[shape].weightNames.enumerated().map { ($1, $0) },
                                 uniquingKeysWith: { a, _ in a })
            return
        }
        return nil
    }

    func has(_ name: String) -> Bool { weights[name] != nil }

    func set(_ values: [String: Float]) {
        guard var component = model.components[BlendShapeWeightsComponent.self] else { return }
        for (name, value) in values {
            if let i = weights[name] { component.weightSet[shape].weights[i] = value }
        }
        model.components.set(component)
    }
}
