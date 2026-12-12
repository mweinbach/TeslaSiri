import CoreImage
import CryptoKit
import Metal
import RealityKit
import Synchronization
import UIKit
import WidgetKit

/// Only the pixels RealityKit draws go into the cache. Identically configured cars can
/// share a still. No VIN, readouts, or interactive callouts are stored.
nonisolated struct VehicleStillKey: Equatable, Sendable {
    let spec: VehicleModelSpec
    let dark: Bool
    let aspect: CGFloat
    let charging: Bool
    let openings: [String]
    let widgetURL: URL?

    @MainActor
    init?(spec: VehicleModelSpec, state: VehicleStageState, dark: Bool, aspect: CGFloat, widgetURL: URL?) {
        // A recorded road or Autopilot ribbon would be misleading on the next launch.
        guard state.mode != .driving else { return nil }
        self.widgetURL = widgetURL
        self.spec = spec
        self.dark = dark
        self.aspect = aspect
        charging = state.mode == .charging
        var open = state.openings
        if state.isChargePortOpen { open.insert(.chargePort) }
        openings = open.map(\.rawValue).sorted()
    }

    var filename: String {
        let parts = [spec.modelID, spec.bodyStyle, spec.paintName ?? "", String(spec.rightHandDrive),
                     String(dark), String(Double(aspect)), String(charging)] + openings
        let digest = SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".png"
    }
}

actor VehicleStillCache {
    static let shared = VehicleStillCache()

    private let directory = URL.cachesDirectory.appending(path: "VehicleStills/v5", directoryHint: .isDirectory)
    private lazy var context = CIContext(options: [.cacheIntermediates: false])

    func image(for key: VehicleStillKey) -> UIImage? {
        let url = directory.appending(path: key.filename)
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
        if let pixels = image.cgImage { publishArtwork(pixels, for: key) }
        return image.preparingForDisplay() ?? image
    }

    func save(_ frame: CIImage, for key: VehicleStillKey) -> UIImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        // Metal starts at the top left, Core Image at the bottom left.
        let upright = frame.oriented(.downMirrored)
        let scale = min(1, 1600 / upright.extent.width)
        let image = upright.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let pixels = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space),
              Self.containsCar(pixels) else { return nil }
        let still = UIImage(cgImage: pixels)
        if let data = still.pngData() {
            try? persist(data, for: key)
        }
        publishArtwork(pixels, for: key)
        return still
    }

    // Keep the original cache independent of VIN. Only export closed-body poses
    // so a previous open door or trunk never looks like a live widget alert.
    private func publishArtwork(_ pixels: CGImage, for key: VehicleStillKey) {
        guard let url = key.widgetURL,
              key.openings.allSatisfy({ key.charging && $0 == VehicleOpening.chargePort.rawValue }) else { return }
        let source = CIImage(cgImage: pixels)
        let scale = min(1, 540 / source.extent.width)
        let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let thumbnail = context.createCGImage(scaled, from: scaled.extent),
              let data = UIImage(cgImage: thumbnail).pngData(),
              data != (try? Data(contentsOf: url)) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            // The dashboard still works without a shared container.
        }
    }

    private func persist(_ data: Data, for key: VehicleStillKey) throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: key.filename), options: .atomic)
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
        let dated = urls.compactMap { url -> (URL, Date)? in
            guard url.pathExtension == "png",
                  let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            return (url, date)
        }
        for (url, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(12) {
            try? files.removeItem(at: url)
        }
    }

    /// Reject empty frames while RealityKit prepares materials. The car fills the middle
    /// of the transparent canvas in both showroom poses.
    private static func containsCar(_ image: CGImage) -> Bool {
        var rgba = [UInt8](repeating: 0, count: 16 * 16 * 4)
        return rgba.withUnsafeMutableBytes { bytes in
            guard let sample = CGContext(data: bytes.baseAddress, width: 16, height: 16, bitsPerComponent: 8,
                                         bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            sample.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            let alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
            return alpha.count(where: { $0 > 180 }) > 12 && alpha.contains(0)
        }
    }
}

/// Installed only until one frame finishes. Always pass the original through to the
/// screen. If a still is missing, copy the texture before RealityKit recycles it.
nonisolated final class VehicleFrameCapture: PostProcessEffect {
    private let pending = Atomic(true)
    private let copyFrame: Bool
    private let completion: @Sendable (CIImage?) -> Void

    init(copyFrame: Bool, completion: @escaping @Sendable (CIImage?) -> Void) {
        self.copyFrame = copyFrame
        self.completion = completion
    }

    func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        let source = context.sourceColorTexture
        guard let blit = context.commandBuffer.makeBlitCommandEncoder() else { return }
        defer { blit.endEncoding() }
        blit.copy(from: source, to: context.targetColorTexture)
        guard pending.exchange(false, ordering: .relaxed) else { return }

        let frame = copyFrame ? copyImage(from: source, using: blit) : nil
        context.commandBuffer.addCompletedHandler { [completion] buffer in
            completion(buffer.status == .completed ? frame : nil)
        }
    }

    private func copyImage(from source: any MTLTexture, using blit: any MTLBlitCommandEncoder) -> CIImage? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: source.pixelFormat, width: source.width, height: source.height, mipmapped: false
        )
        descriptor.usage = .shaderRead
        guard let copy = source.device.makeTexture(descriptor: descriptor),
              let linear = CGColorSpace(name: CGColorSpace.linearSRGB) else { return nil }
        blit.copy(from: source, to: copy)
        // Core Image samples the sRGB texture in linear space. Tagging it as sRGB here
        // would darken the car a second time. CIImage holds the copy until the GPU finishes.
        return CIImage(mtlTexture: copy, options: [.colorSpace: linear])
    }
}
