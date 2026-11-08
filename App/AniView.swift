import RealityKit
import SwiftUI

/// The whole screen: Ani, framed from the knees up, blinking.
struct AniView: View {
    @State private var update: EventSubscription?
    @State private var status = "Loading Ani…"

    var body: some View {
        ZStack(alignment: .bottom) {
            RealityView { content in
                content.camera = .virtual

                let camera = PerspectiveCamera()
                camera.camera.fieldOfViewInDegrees = 30
                camera.look(at: [0, 1.15, 0], from: [0, 1.2, 2.6], relativeTo: nil)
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
                status = ""
                update = content.subscribe(to: SceneEvents.Update.self) { event in
                    blink.step(event.deltaTime)
                }
            }
            .background(Color(white: 0.92))

            if !status.isEmpty {
                Text(status)
                    .font(.footnote)
                    .padding()
            }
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
        guard let model = Self.skinnedModel(in: root),
              let mesh = model.model?.mesh else { return nil }
        var component = BlendShapeWeightsComponent(
            weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
        let set = component.weightSet
        guard let shape = set.indices.first(where: { set[$0].weightNames.contains(morph) }),
              let weight = set[shape].weightNames.firstIndex(of: morph) else { return nil }
        component.weightSet[shape].weights[weight] = 0
        model.components.set(component)
        self.model = model
        self.shape = shape
        self.weight = weight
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

    private static func skinnedModel(in entity: Entity) -> ModelEntity? {
        if let model = entity as? ModelEntity, model.model != nil { return model }
        for child in entity.children {
            if let found = skinnedModel(in: child) { return found }
        }
        return nil
    }
}
