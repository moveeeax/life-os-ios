import RealityKit
import SwiftUI

/// The whole screen: Ani at full height, blinking and moving. A tap switches
/// to the next clip.
struct AniView: View {
    @State private var update: EventSubscription?
    @State private var player: Player?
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
                let player = Player(rig: rig, clip: first)
                self.player = player
                status = ""
                update = content.subscribe(to: SceneEvents.Update.self) { event in
                    blink.step(event.deltaTime)
                    player.step(event.deltaTime)
                }
            }
            .background(Color(white: 0.92))
            .onTapGesture { next() }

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
