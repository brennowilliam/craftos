import Foundation
import simd

struct Ray3 {
    var origin: SIMD3<Float>
    var direction: SIMD3<Float>
}

/// An upright wall surface: a point on it and its horizontal normal.
struct WallPlane {
    var point: SIMD3<Float>
    var normal: SIMD3<Float>

    func hit(_ ray: Ray3, maxDistance: Float = 12) -> SIMD3<Float>? {
        let d = simd_normalize(ray.direction)
        let facing = simd_dot(d, normal)
        guard abs(facing) > 0.02 else { return nil }
        let k = simd_dot(point - ray.origin, normal) / facing
        return k > 0 && k < maxDistance ? ray.origin + d * k : nil
    }

    func distance(to p: SIMD3<Float>) -> Float { abs(simd_dot(p - point, normal)) }

    /// The upright plane through two points on the wall.
    static func through(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> WallPlane? {
        let along = SIMD3<Float>(b.x - a.x, 0, b.z - a.z)
        guard simd_length(along) > 0.1 else { return nil }
        return WallPlane(point: a, normal: simd_normalize(simd_cross(along, SIMD3(0, 1, 0))))
    }

    /// Best upright plane through measured points that agrees roughly with the two taps.
    /// Returns nil when too few points support one.
    static func fit(_ cloud: [SIMD3<Float>], left: SIMD3<Float>, right: SIMD3<Float>) -> (plane: WallPlane, support: Float)? {
        guard let rough = through(left, right) else { return nil }
        let stride = max(1, cloud.count / 700)
        let points = Swift.stride(from: 0, to: cloud.count, by: stride).map { cloud[$0] }
            .filter { rough.distance(to: $0) < 1 }
        guard points.count >= 60 else { return nil }

        var random = SystemRandomNumberGenerator()
        var best: (plane: WallPlane, count: Int)?
        for _ in 0..<200 {
            let a = points[Int.random(in: 0..<points.count, using: &random)]
            let b = points[Int.random(in: 0..<points.count, using: &random)]
            guard let p = through(a, b), plausible(p, rough, left, right) else { continue }
            let count = points.reduce(0) { $0 + (p.distance(to: $1) < 0.03 ? 1 : 0) }
            if count > best?.count ?? 0 { best = (p, count) }
        }
        guard let best, best.count >= 40 else { return nil }

        // Least squares through the supporting points, seen from above.
        let inliers = points.filter { best.plane.distance(to: $0) < 0.03 }
        let mean = inliers.reduce(SIMD3<Float>.zero, +) / Float(inliers.count)
        var xx: Float = 0, xz: Float = 0, zz: Float = 0
        for p in inliers {
            let d = p - mean
            xx += d.x * d.x; xz += d.x * d.z; zz += d.z * d.z
        }
        let angle = 0.5 * atan2(2 * xz, xx - zz)   // direction the wall runs in
        let refined = WallPlane(point: mean, normal: SIMD3(-sin(angle), 0, cos(angle)))
        let support = Float(inliers.count) / Float(points.count)
        return (plausible(refined, rough, left, right) ? refined : best.plane, support)
    }

    private static func plausible(_ p: WallPlane, _ rough: WallPlane, _ left: SIMD3<Float>, _ right: SIMD3<Float>) -> Bool {
        abs(simd_dot(p.normal, rough.normal)) > 0.77   // within about 40 degrees
            && p.distance(to: left) < 0.4 && p.distance(to: right) < 0.4
    }
}

#if !targetEnvironment(simulator)
import ARKit

extension ARFrame {
    /// LiDAR points in world coordinates, leaving out low-confidence ones.
    func depthCloud(step: Int = 6) -> [SIMD3<Float>] {
        guard let scene = sceneDepth, let confidence = scene.confidenceMap else { return [] }
        let map = scene.depthMap
        CVPixelBufferLockBaseAddress(map, .readOnly)
        CVPixelBufferLockBaseAddress(confidence, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(confidence, .readOnly)
            CVPixelBufferUnlockBaseAddress(map, .readOnly)
        }
        guard let depthBase = CVPixelBufferGetBaseAddress(map),
              let confidenceBase = CVPixelBufferGetBaseAddress(confidence) else { return [] }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map)
        let depthRow = CVPixelBufferGetBytesPerRow(map), confidenceRow = CVPixelBufferGetBytesPerRow(confidence)
        let scale = Float(width) / Float(camera.imageResolution.width)
        let k = camera.intrinsics
        let fx = k.columns.0.x * scale, fy = k.columns.1.y * scale
        let cx = k.columns.2.x * scale, cy = k.columns.2.y * scale
        var out: [SIMD3<Float>] = []
        for v in Swift.stride(from: 0, to: height, by: step) {
            let depths = depthBase.advanced(by: v * depthRow).assumingMemoryBound(to: Float32.self)
            let levels = confidenceBase.advanced(by: v * confidenceRow).assumingMemoryBound(to: UInt8.self)
            for u in Swift.stride(from: 0, to: width, by: step) {
                let d = depths[u]
                guard levels[u] >= 1, d.isFinite, d > 0.2, d < 5 else { continue }
                let p = camera.transform * SIMD4<Float>((Float(u) - cx) / fx * d, -(Float(v) - cy) / fy * d, -d, 1)
                out.append(SIMD3(p.x, p.y, p.z))
            }
        }
        return out
    }
}
#endif
