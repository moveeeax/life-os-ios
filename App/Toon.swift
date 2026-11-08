import Foundation
import Metal
import RealityKit

/// Swaps the converted PBR materials for the toon surface shader
/// (App/Toon.metal), with each material's sphere map from the PMX
/// (Resources/materials.json, written by tools/build-model.sh).
@MainActor
enum Toon {
    private struct Spec: Decodable {
        let sphere: String?
        let sphereMode: Int
    }

    /// Returns false when the shader cannot be made (the materials stay PBR).
    @discardableResult
    static func apply(to root: Entity) -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = device.makeDefaultLibrary(),
              let url = Bundle.main.url(forResource: "materials", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let specs = try? JSONDecoder().decode([String: Spec].self, from: data) else { return false }
        let shader = CustomMaterial.SurfaceShader(named: "aniToon", in: library)
        var spheres: [String: TextureResource] = [:]
        func sphere(_ name: String) -> TextureResource? {
            if let t = spheres[name] { return t }
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: base, withExtension: ext),
                  let t = try? TextureResource.load(contentsOf: url) else { return nil }
            spheres[name] = t
            return t
        }

        var made = false
        for model in Rig.models(in: root) {
            guard var component = model.model else { continue }
            component.materials = component.materials.map { material in
                guard let name = material.name,
                      let pbr = material as? PhysicallyBasedMaterial,
                      var toon = try? CustomMaterial(surfaceShader: shader, lightingModel: .unlit) else { return material }
                toon.baseColor = .init(tint: pbr.baseColor.tint, texture: pbr.baseColor.texture.map { .init($0.resource) })
                toon.blending = pbr.blending == .opaque ? .opaque : .transparent(opacity: .init(floatLiteral: 1))
                toon.opacityThreshold = pbr.opacityThreshold
                toon.faceCulling = pbr.faceCulling == .none ? .none : .back
                let spec = specs[name]
                let skin = name.hasSuffix("Skin")
                var mode = Float(spec?.sphereMode ?? 0)
                if let file = spec?.sphere, let texture = sphere(file) {
                    toon.custom.texture = .init(texture)
                } else {
                    mode = 0
                }
                // An added shine at full strength turns cloth to latex; the eyes keep it.
                let shine: Float = name.hasPrefix("Eye") ? 1 : 0.45
                toon.custom.value = [mode, skin ? 1 : 0, shine, 0]
                made = true
                return toon
            }
            model.model = component
        }
        return made
    }
}
