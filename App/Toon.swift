import RealityKit

/// Swaps the converted PBR materials for unlit ones: the texture's own
/// colour, flat, as the site's toon look reads from afar. No custom shader,
/// so the build needs no Metal toolchain; the shadow, rim and PMX sphere
/// maps of the site are not drawn.
@MainActor
enum Toon {
    /// Returns false when no material was swapped (they stay PBR).
    @discardableResult
    static func apply(to root: Entity) -> Bool {
        var made = false
        for model in Rig.models(in: root) {
            guard var component = model.model else { continue }
            component.materials = component.materials.map { material in
                guard let pbr = material as? PhysicallyBasedMaterial else { return material }
                var flat = UnlitMaterial()
                flat.color = .init(tint: pbr.baseColor.tint, texture: pbr.baseColor.texture.map { .init($0.resource) })
                flat.blending = pbr.blending == .opaque ? .opaque : .transparent(opacity: .init(floatLiteral: 1))
                flat.opacityThreshold = pbr.opacityThreshold
                flat.faceCulling = pbr.faceCulling == .none ? .none : .back
                made = true
                return flat
            }
            model.model = component
        }
        return made
    }
}
