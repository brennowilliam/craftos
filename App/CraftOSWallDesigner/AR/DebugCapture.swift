#if !targetEnvironment(simulator)
import ARKit
import CoreImage
import RealityKit
import UIKit

/// Saves what the camera and LiDAR saw at each placement step, to find out why a wall measured wrong.
/// These are photos of someone's home: off until the user turns it on, kept in the app's Documents
/// folder, and replaced by the next recording.
enum DebugCapture {
    private static let queue = DispatchQueue(label: "com.craftos.debugcapture")
    private static let context = CIContext()
    private static var index = 0

    static var folder: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("debug")
    }

    static func startRecording() {
        index = 0
        queue.async {
            guard let folder else { return }
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        DebugLog.write("debug photos on")
    }

    static func save(_ name: String, view: ARView, wall: simd_float4x4?, info: [String: Any] = [:]) {
        guard let folder, let frame = view.session.currentFrame else { return }
        index += 1
        let base = folder.appendingPathComponent("\(index)-\(name)")
        let camera = frame.camera
        var meta = info
        meta["cameraTransform"] = numbers(camera.transform)
        meta["intrinsics"] = [camera.intrinsics.columns.0, camera.intrinsics.columns.1, camera.intrinsics.columns.2].map { [$0.x, $0.y, $0.z] }
        meta["imageResolution"] = [Double(camera.imageResolution.width), Double(camera.imageResolution.height)]
        meta["viewSize"] = [Double(view.bounds.width), Double(view.bounds.height)]
        if let wall { meta["wallTransform"] = numbers(wall) }

        // Copy out of the frame now; ARKit reuses its buffers.
        var depth: Data?, confidence: Data?
        if let scene = frame.sceneDepth {
            depth = bytes(scene.depthMap, pixelSize: 4)
            confidence = scene.confidenceMap.flatMap { bytes($0, pixelSize: 1) }
            meta["depthSize"] = [CVPixelBufferGetWidth(scene.depthMap), CVPixelBufferGetHeight(scene.depthMap)]
        }
        let image = CIImage(cvPixelBuffer: frame.capturedImage).transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
        let photo = context.createCGImage(image, from: image.extent).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.7) }
        queue.async {
            try? photo?.write(to: base.appendingPathExtension("camera.jpg"))
            try? depth?.write(to: base.appendingPathExtension("depth.f32"))
            try? confidence?.write(to: base.appendingPathExtension("confidence.u8"))
            if let json = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
                try? json.write(to: base.appendingPathExtension("json"))
            }
        }
        view.snapshot(saveToHDR: false) { picture in
            let jpeg = picture?.jpegData(compressionQuality: 0.7)
            queue.async { try? jpeg?.write(to: base.appendingPathExtension("screen.jpg")) }
        }
        DebugLog.write("debug photo \(index)-\(name)")
    }

    private static func numbers(_ m: simd_float4x4) -> [[Float]] {
        [m.columns.0, m.columns.1, m.columns.2, m.columns.3].map { [$0.x, $0.y, $0.z, $0.w] }
    }

    private static func bytes(_ buffer: CVPixelBuffer, pixelSize: Int) -> Data? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(buffer), used = CVPixelBufferGetWidth(buffer) * pixelSize
        var out = Data(capacity: used * CVPixelBufferGetHeight(buffer))
        for y in 0..<CVPixelBufferGetHeight(buffer) {
            out.append(start.advanced(by: y * row).assumingMemoryBound(to: UInt8.self), count: used)
        }
        return out
    }
}
#endif
