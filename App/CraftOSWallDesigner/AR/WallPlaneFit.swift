import Foundation
import simd

struct Ray3 {
    var origin: SIMD3<Float>
    var direction: SIMD3<Float>
}

/// Turns a depth-map pixel into a world point. `intrinsics` belong to the full camera image, so they
/// are scaled to the much smaller depth map. Camera space is x right, y up, z towards the viewer,
/// for the sensor's native landscape image.
struct DepthCamera {
    var fx, fy, cx, cy: Float
    var transform: simd_float4x4

    init(intrinsics k: simd_float3x3, imageWidth: Float, depthWidth: Float, transform: simd_float4x4) {
        let scale = depthWidth / imageWidth
        fx = k.columns.0.x * scale; fy = k.columns.1.y * scale
        cx = k.columns.2.x * scale; cy = k.columns.2.y * scale
        self.transform = transform
    }

    func world(column u: Int, row v: Int, depth d: Float) -> SIMD3<Float> {
        let p = transform * SIMD4<Float>((Float(u) - cx) / fx * d, -(Float(v) - cy) / fy * d, -d, 1)
        return SIMD3(p.x, p.y, p.z)
    }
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

    /// Moves the wall nearer or farther until two sight lines land `width` apart on it. Aim is
    /// accurate even when distance readings are not, so one real width fixes the whole placement.
    func moved(soThat left: Ray3, and right: Ray3, span width: Float) -> WallPlane? {
        func shifted(_ d: Float) -> WallPlane { WallPlane(point: point - normal * d, normal: normal) }
        func span(_ p: WallPlane) -> Float? {
            guard let a = p.hit(left, maxDistance: 30), let b = p.hit(right, maxDistance: 30) else { return nil }
            return simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z))
        }
        // Each hit moves in a straight line as the wall moves, so the span grows linearly.
        guard let s0 = span(self), let s1 = span(shifted(0.5)) else { return nil }
        let perMeter = (s1 - s0) / 0.5
        guard perMeter > 0.02 else { return nil }
        let out = shifted((width - s0) / perMeter)
        guard let check = span(out), abs(check - width) < 0.02, out.hit(left) != nil, out.hit(right) != nil else { return nil }
        return out
    }

    /// The upright plane through two points on the wall.
    static func through(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> WallPlane? {
        let along = SIMD3<Float>(b.x - a.x, 0, b.z - a.z)
        guard simd_length(along) > 0.1 else { return nil }
        return WallPlane(point: a, normal: simd_normalize(simd_cross(along, SIMD3(0, 1, 0))))
    }

    /// Best upright plane through the measured points between the two taps. Points from the rest of
    /// the room are ignored, or they outvote a narrow wall. Returns nil unless the points between
    /// the taps mostly agree on one surface; the taps alone are the better guess then.
    /// Why the last fit succeeded or failed, for the log.
    private(set) static var lastFitNote = ""

    static func fit(_ cloud: [SIMD3<Float>], left: SIMD3<Float>, right: SIMD3<Float>) -> (plane: WallPlane, support: Float)? {
        guard let rough = through(left, right) else { return nil }
        var along = right - left
        along.y = 0
        let span = simd_length(along), bottom = min(left.y, right.y) - 0.2   // keep the floor out
        along /= span
        let between = cloud.filter {
            let u = simd_dot($0 - left, along)
            return u > 0.02 && u < span - 0.02 && $0.y > bottom && rough.distance(to: $0) < 0.5
        }
        let stride = max(1, between.count / 700)
        let points = Swift.stride(from: 0, to: between.count, by: stride).map { between[$0] }
        lastFitNote = "\(between.count) of \(cloud.count) points between the edges"
        guard points.count >= 40 else { return nil }

        var random = SystemRandomNumberGenerator()
        var best: (plane: WallPlane, count: Int)?
        for _ in 0..<200 {
            let a = points[Int.random(in: 0..<points.count, using: &random)]
            let b = points[Int.random(in: 0..<points.count, using: &random)]
            guard let p = through(a, b), plausible(p, rough, left, right) else { continue }
            let count = points.reduce(0) { $0 + (p.distance(to: $1) < 0.04 ? 1 : 0) }
            if count > best?.count ?? 0 { best = (p, count) }
        }
        lastFitNote += ", best plane holds \(best?.count ?? 0) of \(points.count)"
        // Most points must agree, or it is not clearly one flat wall: keep the line through the edges.
        guard let best, best.count * 5 >= points.count * 3 else { return nil }

        // Least squares through the supporting points, seen from above.
        let inliers = points.filter { best.plane.distance(to: $0) < 0.04 }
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
        // The edges already fix the wall; the fit may only refine it. A large turn means it caught a
        // neighbouring wall or furniture: one turned 22 degrees made a 41 3/4" wall read 45 1/2".
        abs(simd_dot(p.normal, rough.normal)) > 0.9903   // within 8 degrees
            && p.distance(to: left) < 0.1 && p.distance(to: right) < 0.1
    }
}

#if !targetEnvironment(simulator)
import ARKit

extension ARFrame {
    /// LiDAR points in world coordinates, leaving out low-confidence ones.
    func depthCloud(step: Int = 4) -> [SIMD3<Float>] {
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
        let lens = DepthCamera(intrinsics: camera.intrinsics, imageWidth: Float(camera.imageResolution.width),
                               depthWidth: Float(width), transform: camera.transform)
        var out: [SIMD3<Float>] = []
        for v in Swift.stride(from: 0, to: height, by: step) {
            let depths = depthBase.advanced(by: v * depthRow).assumingMemoryBound(to: Float32.self)
            let levels = confidenceBase.advanced(by: v * confidenceRow).assumingMemoryBound(to: UInt8.self)
            for u in Swift.stride(from: 0, to: width, by: step) {
                let d = depths[u]
                guard levels[u] >= 1, d.isFinite, d > 0.2, d < 5 else { continue }
                out.append(lens.world(column: u, row: v, depth: d))
            }
        }
        return out
    }
}
#endif
