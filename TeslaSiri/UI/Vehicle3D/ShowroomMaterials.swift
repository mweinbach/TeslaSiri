import Metal
import RealityKit
import TeslaVehicleKit
import UIKit

@MainActor
enum ShowroomMaterials {
    private static let library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary()

    static let layerName = "ShowroomClearcoat"

    /// Keep each finish on the original panel hierarchy so it follows articulated parts.
    static func addClearcoat(to scene: VehicleScene) -> [ModelEntity] {
        let rgb = scene.parkedHighlightRGB
        let paint = SIMD4<Float>(Float(rgb >> 16), Float((rgb >> 8) & 255), Float(rgb & 255), 255) / 255
        return addLayer("showroomClearcoat", to: scene, paths: scene.studioPaintPaths, tint: paint)
            + addLayer("showroomRim", to: scene, paths: scene.studioRimPaths, tint: .one)
            + addLayer("showroomTrim", to: scene, paths: scene.studioTrimPaths, tint: .one)
            + addLayer("showroomCanopy", to: scene, paths: scene.studioCanopyPaths, tint: .one)
    }

    private static func addLayer(
        _ shader: String, to scene: VehicleScene, paths: [String], tint: SIMD4<Float>
    ) -> [ModelEntity] {
        guard !paths.isEmpty, let library, var material = try? CustomMaterial(
            surfaceShader: .init(named: shader, in: library),
            geometryModifier: .init(named: "showroomCoatOffset", in: library),
            lightingModel: .unlit
        ) else { return [] }
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        material.writesDepth = false
        material.custom.value = tint * tint
        return paths.compactMap { path in
            guard let panel = scene.node(at: path), let model = panel.components[ModelComponent.self] else { return nil }
            let coat = ModelEntity(mesh: model.mesh, materials: [material])
            coat.name = layerName
            panel.addChild(coat)
            return coat
        }
    }

    static func reflection(_ color: UIColor, intensity: Float, floor: TextureResource?) -> any Material {
        if let library, var material = try? CustomMaterial(
            surfaceShader: .init(named: "showroomReflection", in: library),
            lightingModel: .unlit
        ) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let tint = SIMD4<Float>(Float(red), Float(green), Float(blue), 1)
            material.custom.value = tint * tint * intensity
            if let floor { material.custom.texture = .init(floor) }
            material.faceCulling = .front
            return material
        }
        var fallback = UnlitMaterial(color: UIColor(white: 0.14, alpha: 1))
        fallback.faceCulling = .front
        return fallback
    }
}
