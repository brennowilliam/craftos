import SwiftUI
import ARKit
import RealityKit
import CraftCore
import WallPanelEngine

/// Shows the layout on the real wall. A scanned wall appears by itself, because the preview keeps
/// using the scan's AR session. For other walls, or to place it again, the user taps the wall's
/// left edge, right edge, floor line and, when measuring a new wall, ceiling line. The wall surface
/// is fitted to LiDAR depth and every tap is projected onto it.
struct ARWallPreviewScreen: View {
    @Environment(DesignSession.self) private var session
    #if !targetEnvironment(simulator)
    @State private var controller = ARPreviewController()
    #endif

    var body: some View {
        #if targetEnvironment(simulator)
        ContentUnavailableView("AR needs a device", systemImage: "arkit",
                               description: Text("Run on an iPhone or iPad to see the layout on your wall."))
        #else
        arBody
        #endif
    }

    #if !targetEnvironment(simulator)
    var arBody: some View {
        ZStack(alignment: .bottom) {
            ARViewContainer(controller: controller, layout: session.layout, scanned: session.scannedPlacement,
                            onMeasured: session.isMeasuringByTaps ? { session.setTappedWall(width: $0, height: $1) } : nil) { obstruction in
                session.addObstruction(obstruction)
            }
            .ignoresSafeArea()

            VStack(spacing: 10) {
                Text(controller.isMapping ? "Mapping the wall…" : controller.instruction)
                    .font(.callout).multilineTextAlignment(.center)
                    .padding(10).background(.thinMaterial, in: .rect(cornerRadius: 10))
                if let w = controller.measuredWidth, !session.isMeasuringByTaps {
                    Button("Use AR width \(w.formattedFeetInches(denominator: 8))") {
                        session.wall.width = Measured(w, source: .arTap)
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
                if controller.step == .ceiling {
                    Button("Skip: keep \(session.wall.height.value.formattedFeetInches(denominator: 2)) high") {
                        controller.finish(height: nil, layout: session.layout)
                    }
                    .buttonStyle(.bordered).background(.thinMaterial, in: .capsule)
                }
                HStack {
                    if controller.placedFromScan {
                        Button("Re-place by tapping") { controller.reset() }
                    } else {
                        Button("Reset") { controller.reset() }
                        if let scanned = session.scannedPlacement {
                            Button("Use scan") { controller.placeFromScan(scanned, layout: session.layout) }
                        }
                    }
                    Toggle("Tap outlets", isOn: $controller.outletMode).toggleStyle(.button)
                        .disabled(!controller.isPlaced)
                    Button("Detect") { controller.detectOutlets() }
                        .disabled(!controller.isPlaced)
                }
                .buttonStyle(.borderedProminent)
                .font(.footnote)
                Text(controller.status)
                    .font(.caption2.monospaced())
                    .padding(6).background(.thinMaterial, in: .rect(cornerRadius: 6))
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 24)
        }
        .overlay(alignment: .top) {
            Toggle(isOn: $controller.savesPhotos) {
                Label(controller.savesPhotos ? "Saving debug photos of this room" : "Save debug photos", systemImage: "camera")
            }
            .toggleStyle(.button).font(.caption).tint(.red)
            .background(.thinMaterial, in: .capsule)
            .padding(.top, 8)
        }
        .navigationTitle("AR preview")
        .navigationBarTitleDisplayMode(.inline)
    }
    #endif
}

#if !targetEnvironment(simulator)

@Observable
final class ARPreviewController {
    enum Step { case left, right, floor, ceiling, done }

    static let firstInstruction = "Stand back so you can see the wall. Tap its left edge, about knee height."

    var instruction = ARPreviewController.firstInstruction
    var step: Step = .left
    var isPlaced = false
    var placedFromScan = false
    /// What AR sees right now, shown on screen so a screenshot explains a failure.
    var status = "starting…"
    var isMapping = false
    var outletMode = false
    /// Off until the user asks for it: the photos show their home.
    var savesPhotos = false {
        didSet { if savesPhotos && !oldValue { DebugCapture.startRecording() } }
    }
    /// Distance between the left and right edge taps.
    var measuredWidth: Length?

    @ObservationIgnored weak var arView: ARView?
    @ObservationIgnored var onObstruction: ((Obstruction) -> Void)?
    /// Set when the taps measure the wall (width, height), instead of placing a wall of known size.
    @ObservationIgnored var onMeasured: ((Length, Length?) -> Void)?
    @ObservationIgnored private var leftTap: Tap?
    @ObservationIgnored private var plane: WallPlane?
    @ObservationIgnored private var span: Float = 0
    /// False when LiDAR points did not clearly line up with the wall.
    @ObservationIgnored private var isConfident = true
    @ObservationIgnored private var markers: [AnchorEntity] = []
    @ObservationIgnored private var anchor: AnchorEntity?
    @ObservationIgnored private var wallTransform: simd_float4x4?
    @ObservationIgnored private var lowestTapY: Float = 0
    @ObservationIgnored private var lastTap = "none"
    @ObservationIgnored private var lastLayout: WallLayout?
    @ObservationIgnored private var obstructionCounter = 0
    /// Changes on reset so a pending retry from before it is dropped.
    @ObservationIgnored private var generation = 0

    func reset() {
        generation += 1
        if let anchor { arView?.scene.removeAnchor(anchor) }
        markers.forEach { arView?.scene.removeAnchor($0) }
        markers = []
        anchor = nil; wallTransform = nil; leftTap = nil; plane = nil; span = 0; lastLayout = nil
        step = .left
        isPlaced = false; placedFromScan = false; isMapping = false; outletMode = false; measuredWidth = nil
        instruction = Self.firstInstruction
    }

    /// Puts the layout where the room scan found this wall.
    func placeFromScan(_ t: simd_float4x4, layout: WallLayout?) {
        reset()
        wallTransform = t
        step = .done
        let a = AnchorEntity(world: t)
        arView?.scene.addAnchor(a)
        anchor = a
        isPlaced = true
        placedFromScan = true
        instruction = "Point the phone at the wall you scanned. The trim should be on it."
        DebugLog.write("placed from scan at \(DebugLog.text(SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z))), layout \(layout == nil ? "missing" : "ok")")
        render(layout, force: true)
    }

    func update(_ frame: ARFrame) {
        let tracking: String
        switch frame.camera.trackingState {
        case .normal: tracking = "tracking ok"
        case .notAvailable: tracking = "no tracking"
        case .limited(.initializing): tracking = "starting"
        case .limited(.relocalizing): tracking = "finding room"
        case .limited(.excessiveMotion): tracking = "too fast"
        case .limited(.insufficientFeatures): tracking = "too dark/plain"
        case .limited: tracking = "limited"
        }
        let planes = frame.anchors.compactMap { $0 as? ARPlaneAnchor }
        let vertical = planes.filter { $0.alignment == .vertical }.count
        let mesh = frame.anchors.filter { $0 is ARMeshAnchor }.count
        let placed = placedFromScan ? "scan" : (isPlaced ? "taps" : "no")
        let new = "\(tracking) · walls \(vertical) floors \(planes.count - vertical) mesh \(mesh) · placed: \(placed) · tap: \(lastTap)"
        guard new != status else { return }
        status = new
        let c = frame.camera.transform.columns.3
        DebugLog.write("\(new) · camera \(DebugLog.text(SIMD3(c.x, c.y, c.z)))")
    }

    func handleTap(at point: CGPoint, layout: WallLayout?) {
        guard !isMapping else { return }
        switch step {
        case .left, .right:
            isMapping = true
            placeEdge(at: point, layout: layout, attemptsLeft: 5, generation: generation)
        case .floor: setFloor(at: point, layout: layout)
        case .ceiling: setCeiling(at: point, layout: layout)
        case .done: if outletMode { markOutlet(at: point, layout: layout) }
        }
    }

    private struct Tap {
        var world: SIMD3<Float>
        var ray: Ray3
        /// Everything LiDAR saw at that moment, used to fit the wall surface.
        var cloud: [SIMD3<Float>]
    }

    private func ray(at point: CGPoint) -> Ray3? {
        arView?.ray(through: point).map { Ray3(origin: $0.origin, direction: $0.direction) }
    }

    private func capture(_ name: String, tap: CGPoint? = nil) {
        guard savesPhotos, let arView else { return }
        var info: [String: Any] = ["step": name, "width": Double(span)]
        if let tap { info["tap"] = [Double(tap.x), Double(tap.y)] }
        DebugCapture.save(name, view: arView, wall: wallTransform, info: info)
    }

    /// Depth can be missing for a moment, so retry for about a second before giving up.
    private func placeEdge(at point: CGPoint, layout: WallLayout?, attemptsLeft: Int, generation: Int) {
        guard generation == self.generation else { return }
        guard let world = surfacePoint(at: point), let ray = ray(at: point) else {
            if attemptsLeft > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.placeEdge(at: point, layout: layout, attemptsLeft: attemptsLeft - 1, generation: generation)
                }
            } else {
                isMapping = false
                instruction = trackingHint()
                DebugLog.write("tap missed: \(instruction)")
            }
            return
        }
        isMapping = false
        let frame = arView?.session.currentFrame
        let tap = Tap(world: world, ray: ray, cloud: frame?.depthCloud() ?? [])
        DebugLog.write("\(step) tap \(DebugLog.text(world)) via \(lastTap), camera \(DebugLog.text(ray.origin)), depth points \(tap.cloud.count)")
        if let frame { logHealth(frame) }
        // Both come from the same depth map, so a large gap would mean the points are placed wrongly.
        if let gap = tap.cloud.map({ simd_distance($0, world) }).min() { DebugLog.write(String(format: "nearest depth point to tap: %.2f", gap)) }
        capture("\(step)", tap: point)
        if let left = leftTap {
            placeWall(left: left, right: tap, layout: layout)
        } else {
            leftTap = tap
            addMarker(at: world)
            step = .right
            instruction = "Now tap the wall's right edge, about knee height."
        }
    }

    private func trackingHint() -> String {
        guard let camera = arView?.session.currentFrame?.camera else {
            return "The camera isn't running. Go back and open AR again."
        }
        switch camera.trackingState {
        case .notAvailable, .limited(.initializing):
            return "AR is still starting. Move the phone slowly side to side, then tap again."
        case .limited(.relocalizing):
            return "Finding the room again. Point at where you started, then tap again."
        case .limited(.insufficientFeatures):
            return "Too dark or too plain to track. Add light, or include furniture or the floor in view, then tap again."
        case .limited(.excessiveMotion):
            return "Moving too fast. Hold steadier, then tap again."
        default:
            return "Couldn't measure that spot. Step a little closer and tap again."
        }
    }

    /// LiDAR distance straight from the current frame. Needs no detected wall or finished mesh.
    private func depthPoint(at point: CGPoint, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> SIMD3<Float>? {
        guard let arView, let frame = arView.session.currentFrame, let map = frame.sceneDepth?.depthMap else { return nil }
        switch frame.camera.trackingState {
        case .notAvailable, .limited(.initializing), .limited(.relocalizing): return nil   // no stable position yet
        default: break
        }
        let size = arView.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let image = CGPoint(x: point.x / size.width, y: point.y / size.height)
            .applying(frame.displayTransform(for: .portrait, viewportSize: size).inverted())
        guard (0..<1).contains(image.x), (0..<1).contains(image.y) else { return nil }
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return nil }
        let column = Int(image.x * CGFloat(CVPixelBufferGetWidth(map))), row = Int(image.y * CGFloat(CVPixelBufferGetHeight(map)))
        let depth = base.advanced(by: row * CVPixelBufferGetBytesPerRow(map)).assumingMemoryBound(to: Float32.self)[column]
        let back = frame.camera.transform.columns.2
        let direction = simd_normalize(ray.direction)
        let ahead = simd_dot(direction, -SIMD3<Float>(back.x, back.y, back.z))
        guard depth.isFinite, depth > 0.1, depth < 6, ahead > 0.1 else { return nil }
        return ray.origin + direction * (depth / ahead)   // the map stores distance along the camera axis
    }

    /// Finds the real surface under a screen point: a detected wall, the LiDAR mesh, then estimates.
    private func surfacePoint(at point: CGPoint) -> SIMD3<Float>? {
        guard let arView, let ray = arView.ray(through: point) else { lastTap = "no ray"; return nil }
        func position(_ hit: ARRaycastResult) -> SIMD3<Float> {
            SIMD3(hit.worldTransform.columns.3.x, hit.worldTransform.columns.3.y, hit.worldTransform.columns.3.z)
        }
        let wall = arView.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .vertical).first.map(position)
        let mesh = meshHit(from: ray.origin, direction: ray.direction, length: 10)
        if let wall, let mesh {
            // A mesh hit well in front means the detected plane is a wall further back.
            let useMesh = simd_distance(ray.origin, mesh) < simd_distance(ray.origin, wall) - 0.25
            lastTap = useMesh ? "mesh" : "wall"
            return useMesh ? mesh : wall
        }
        if let hit = wall ?? mesh { lastTap = wall == nil ? "mesh" : "wall"; return hit }
        if let p = depthPoint(at: point, ray: ray) { lastTap = "depth"; return p }
        if let hit = arView.raycast(from: point, allowing: .estimatedPlane, alignment: .any).first { lastTap = "estimate"; return position(hit) }
        if let hit = arView.raycast(from: point, allowing: .existingPlaneInfinite, alignment: .vertical).first {
            let p = position(hit)
            if simd_distance(ray.origin, p) < 10 { lastTap = "far wall"; return p }
        }
        lastTap = "missed"
        return nil
    }

    private func meshHit(from origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> SIMD3<Float>? {
        arView?.scene.raycast(origin: origin, direction: simd_normalize(direction), length: length,
                              query: .nearest, mask: .sceneUnderstanding, relativeTo: nil).first?.position
    }

    private func addMarker(at world: SIMD3<Float>) {
        let a = AnchorEntity(world: world)
        a.addChild(ModelEntity(mesh: .generateSphere(radius: 0.02), materials: [UnlitMaterial(color: .systemBlue)]))
        arView?.scene.addAnchor(a)
        markers.append(a)
    }

    /// Height of the floor under the wall, if ARKit has found it.
    private func floorHeight(below y: Float) -> Float? {
        let planes = (arView?.session.currentFrame?.anchors ?? [])
            .compactMap { $0 as? ARPlaneAnchor }
            .filter { $0.alignment == .horizontal }
            .map { (plane: $0, y: ($0.transform * SIMD4<Float>($0.center, 1)).y) }
            .filter { $0.y < y + 0.05 && $0.y > y - 3 }
        let floors = planes.filter { if case .floor = $0.plane.classification { return true } else { return false } }
        if let biggest = floors.max(by: { $0.plane.planeExtent.width * $0.plane.planeExtent.height
                                        < $1.plane.planeExtent.width * $1.plane.planeExtent.height }) {
            return biggest.y
        }
        return !ARPlaneAnchor.isClassificationSupported
            ? planes.map(\.y).min() : nil
    }

    static let placedInstruction = "Here's your wall. The blue outline should match its edges. If it doesn't, Reset and tap again."

    private func markOutlet(at point: CGPoint, layout: WallLayout?) {
        guard let p = wallPoint(at: point, layout: layout) else {
            instruction = "That's outside the wall. Tap the outlet itself."
            return
        }
        obstructionCounter += 1
        instruction = "Outlet marked."
        onObstruction?(Obstruction(id: "T\(obstructionCounter)", kind: .outlet, centerX: p.x, centerY: p.y,
                                   detectedBy: .manual, confirmed: true))
    }

    private func placeWall(left: Tap, right: Tap, layout: WallLayout?) {
        // Taps give a rough wall. LiDAR points across it give its real angle and distance.
        let fitted = WallPlane.fit(left.cloud + right.cloud, left: left.world, right: right.world)
        guard var wall = fitted?.plane ?? WallPlane.through(left.world, right.world) else {
            instruction = "Those taps are too close together. Tap the wall's right edge."
            return
        }
        let camera = right.ray.origin
        if simd_dot(camera - wall.point, wall.normal) < 0 { wall.normal = -wall.normal }   // face the room
        let y = SIMD3<Float>(0, 1, 0)
        let x = simd_cross(y, wall.normal)   // left to right, seen from the room
        let a = wall.hit(left.ray) ?? left.world, b = wall.hit(right.ray) ?? right.world
        let along = simd_dot(b - a, x)       // negative if the edges were tapped right to left
        guard abs(along) > 0.3 else {
            instruction = "Those taps are too close together. Tap the wall's right edge."
            return
        }
        let start = along > 0 ? a : b
        isConfident = fitted != nil
        plane = wall
        span = abs(along)
        measuredWidth = .meters(Double(span))
        lowestTapY = min(a.y, b.y)
        let floor = floorHeight(below: lowestTapY)

        var t = matrix_identity_float4x4
        t.columns.0 = SIMD4(x, 0)
        t.columns.1 = SIMD4(y, 0)
        t.columns.2 = SIMD4(wall.normal, 0)
        t.columns.3 = SIMD4(start.x, floor ?? lowestTapY, start.z, 1)
        wallTransform = t
        let turned = WallPlane.through(left.world, right.world).map { abs(simd_dot($0.normal, wall.normal)) } ?? 1
        DebugLog.write(String(format: "wall: width %.2f, fitted %@, support %.0f%%, turned %.0f deg from taps, floor %@",
                              span, fitted == nil ? "no" : "yes", (fitted?.support ?? 0) * 100,
                              acos(min(1, turned)) * 180 / .pi, floor.map { String(format: "%.2f", $0) } ?? "unknown"))

        let anchorEntity = AnchorEntity(world: t)
        arView?.scene.addAnchor(anchorEntity)
        anchor = anchorEntity
        markers.forEach { arView?.scene.removeAnchor($0) }
        markers = []
        addMarker(at: a); addMarker(at: b)
        drawOutline(width: span, height: layout.map { Float($0.wall.height.meters) } ?? 2.4)
        if floor == nil {
            step = .floor
            instruction = "Now tap the line where this wall meets the floor."
        } else {
            askForCeiling(layout: layout)
        }
    }

    /// Floor and ceiling taps only need the wall surface, so nothing has to be detected there.
    private func setFloor(at point: CGPoint, layout: WallLayout?) {
        guard let plane, var t = wallTransform, let p = ray(at: point).flatMap({ plane.hit($0) }), p.y < lowestTapY + 0.1 else {
            instruction = "Tap lower, right where the wall meets the floor."
            return
        }
        capture("floor", tap: point)
        DebugLog.write(String(format: "floor tap y %.2f, %.2f below the edge taps", p.y, lowestTapY - p.y))
        t.columns.3.y = p.y
        wallTransform = t
        anchor?.transform = Transform(matrix: t)
        askForCeiling(layout: layout)
    }

    private func askForCeiling(layout: WallLayout?) {
        guard onMeasured != nil else { finish(height: nil, layout: layout); return }
        step = .ceiling
        instruction = "Tilt up slowly and tap the line where this wall meets the ceiling."
    }

    private func setCeiling(at point: CGPoint, layout: WallLayout?) {
        guard let plane, let t = wallTransform, let p = ray(at: point).flatMap({ plane.hit($0) }),
              (1.2...6).contains(p.y - t.columns.3.y) else {
            instruction = "That doesn't look like the ceiling. Tap where this wall meets the ceiling."
            return
        }
        capture("ceiling", tap: point)
        finish(height: p.y - t.columns.3.y, layout: layout)
    }

    func finish(height: Float?, layout: WallLayout?) {
        DebugLog.write("placed by taps: width \(span) height \(height.map { "\($0)" } ?? "kept")")
        step = .done
        isPlaced = true
        instruction = isConfident ? Self.placedInstruction
            : "The phone couldn't see this wall clearly, so its size and position may be wrong. Clean the lenses, take the case off, then Reset and tap again."
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.generation == current else { return }
            self.capture("result")
        }
        render(layout, force: true)
        // Updates the design, which renders again at the real size.
        onMeasured?(.meters(Double(span)), height.map { .meters(Double($0)) })
    }

    /// See-through wall rectangle with solid edges, to judge the placement apart from the trim.
    private func drawOutline(width: Float, height: Float) {
        guard let anchor else { return }
        anchor.children.removeAll()
        let fill = ModelEntity(mesh: .generatePlane(width: width, height: height),
                               materials: [UnlitMaterial(color: UIColor.systemBlue.withAlphaComponent(0.12))])
        fill.position = SIMD3(width / 2, height / 2, 0.002)
        anchor.addChild(fill)
        let line: Float = 0.012
        let edges: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(width / 2, 0), SIMD2(width, line)), (SIMD2(width / 2, height), SIMD2(width, line)),
            (SIMD2(0, height / 2), SIMD2(line, height)), (SIMD2(width, height / 2), SIMD2(line, height)),
        ]
        for (center, size) in edges {
            let e = ModelEntity(mesh: .generateBox(width: size.x, height: size.y, depth: 0.004),
                                materials: [UnlitMaterial(color: .systemBlue)])
            e.position = SIMD3(center.x, center.y, 0.004)
            anchor.addChild(e)
        }
    }

    /// Records whether the sensors are giving usable data.
    private func logHealth(_ frame: ARFrame) {
        let info = ProcessInfo.processInfo
        let config = arView?.session.configuration as? ARWorldTrackingConfiguration
        DebugLog.write("health: light \(Int(frame.lightEstimate?.ambientIntensity ?? -1)), features \(frame.rawFeaturePoints?.points.count ?? 0), "
            + "depth \(frame.sceneDepth == nil ? "no" : "yes"), mesh on \(config?.sceneReconstruction == .mesh), planes on \(config.map { !$0.planeDetection.isEmpty } ?? false), "
            + "thermal \(info.thermalState.rawValue), low power \(info.isLowPowerModeEnabled)")
    }

    /// Screen point -> wall coordinates from the bottom-left corner. Uses the placed wall itself,
    /// so it works on blank areas too. Nil when the point is off the wall.
    private func wallPoint(at point: CGPoint, layout: WallLayout?) -> (x: Length, y: Length)? {
        guard let t = wallTransform, let ray = arView?.ray(through: point) else { return nil }
        let inverse = t.inverse
        let o = inverse * SIMD4<Float>(ray.origin, 1)
        let d = inverse * SIMD4<Float>(ray.direction, 0)
        guard abs(d.z) > 0.001 else { return nil }
        let k = -o.z / d.z
        guard k > 0 else { return nil }
        let x = o.x + d.x * k, y = o.y + d.y * k
        guard x >= 0, y >= 0 else { return nil }
        if let wall = layout?.wall, x > Float(wall.width.meters) || y > Float(wall.height.meters) { return nil }
        return (.meters(Double(x)), .meters(Double(y)))
    }

    func render(_ layout: WallLayout?, force: Bool = false) {
        guard isPlaced, let anchor, let layout else { return }
        if !force, layout == lastLayout { return }
        lastLayout = layout
        drawOutline(width: Float(layout.wall.width.meters), height: Float(layout.wall.height.meters))

        let flagged = Set(layout.issues.filter { $0.severity >= .warning }.flatMap(\.pieceIds))
        let trim = SimpleMaterial(color: UIColor(white: 0.97, alpha: 1), roughness: 0.55, isMetallic: false)
        let warn = SimpleMaterial(color: .systemOrange, roughness: 0.55, isMetallic: false)
        for p in layout.pieces {
            let thickness = layout.profile(p.profileId)?.thickness ?? .inches(0.75)
            let w = Float(p.rect.width.meters), h = Float(p.rect.height.meters), d = Float(thickness.meters)
            let e = ModelEntity(mesh: .generateBox(width: w, height: h, depth: d),
                                materials: [flagged.contains(p.id) ? warn : trim])
            e.position = SIMD3(Float(p.rect.minX.meters) + w / 2, Float(p.rect.minY.meters) + h / 2, d / 2)
            anchor.addChild(e)
        }
        let conflicts = Set(layout.issues.filter { $0.code == "coversObstruction" }.compactMap(\.relatedId))
        for o in layout.obstructions {
            let color: UIColor = conflicts.contains(o.id) ? .systemRed : (o.confirmed ? .systemGreen : .systemYellow)
            let e = ModelEntity(mesh: .generatePlane(width: Float(o.width.meters), height: Float(o.height.meters)),
                                materials: [UnlitMaterial(color: color.withAlphaComponent(0.6))])
            e.position = SIMD3(Float(o.centerX.meters), Float(o.centerY.meters), 0.025)
            anchor.addChild(e)
        }
    }

    func detectOutlets() {
        guard let arView, let frame = arView.session.currentFrame else { return }
        let detector = OutletDetector.shared
        guard detector.isAvailable else {
            instruction = "No outlet model in this build yet. Toggle Tap outlets and tap each one."
            return
        }
        instruction = "Looking for outlets and switches…"
        let viewport = arView.bounds.size
        let toView = frame.displayTransform(for: .portrait, viewportSize: viewport)
        detector.detect(in: frame.capturedImage) { [weak self] detections in
            guard let self else { return }
            var found = 0
            for d in detections {
                // Vision: origin bottom-left. Image-normalized top-left -> view-normalized -> points.
                let imagePoint = CGPoint(x: d.boundingBox.midX, y: 1 - d.boundingBox.midY)
                let v = imagePoint.applying(toView)
                let screen = CGPoint(x: v.x * viewport.width, y: v.y * viewport.height)
                guard let p = self.wallPoint(at: screen, layout: self.lastLayout) else { continue }
                self.obstructionCounter += 1
                found += 1
                self.onObstruction?(Obstruction(id: "V\(self.obstructionCounter)", kind: d.kind, centerX: p.x, centerY: p.y,
                                                detectedBy: .vision, confidence: Double(d.confidence), confirmed: false))
            }
            self.instruction = found == 0 ? "Nothing found. Try closer, or tap them by hand."
                : "Found \(found). Confirm them in the designer."
        }
    }
}

struct ARViewContainer: UIViewRepresentable {
    let controller: ARPreviewController
    let layout: WallLayout?
    /// Set when this wall came from a scan whose AR session is still running.
    let scanned: simd_float4x4?
    let onMeasured: ((Length, Length?) -> Void)?
    let onObstruction: (Obstruction) -> Void

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        let hub = ARHub.shared
        if scanned == nil { _ = hub.makeFreshSession() }
        view.session = hub.session
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh   // LiDAR: taps work on blank walls
            view.environment.sceneUnderstanding.options.insert(.collision)
        }
        let controller = controller
        hub.onFrame = { [weak controller] in controller?.update($0) }
        hub.takeOver()
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) { config.frameSemantics.insert(.sceneDepth) }
        DebugLog.write("session run: \(Int(config.videoFormat.imageResolution.width))x\(Int(config.videoFormat.imageResolution.height)) \(config.videoFormat.framesPerSecond)fps")
        hub.session.run(config)   // no reset options: a scanned room keeps its coordinates
        context.coordinator.keepsRunning = scanned != nil
        DebugLog.write("AR opened, scanned wall: \(scanned != nil)")
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:))))
        let coaching = ARCoachingOverlayView(frame: view.bounds)
        coaching.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        coaching.session = view.session
        coaching.goal = .tracking
        coaching.isUserInteractionEnabled = false   // never block taps if a plain wall is slow to detect
        view.addSubview(coaching)
        controller.arView = view
        controller.onObstruction = onObstruction
        controller.onMeasured = onMeasured
        if let scanned {
            // Observable state must not change while SwiftUI is building the view.
            let layout = layout
            DispatchQueue.main.async { controller.placeFromScan(scanned, layout: layout) }
        }
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.layout = layout
        controller.onObstruction = onObstruction
        controller.onMeasured = onMeasured
        controller.render(layout)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        ARHub.shared.onFrame = nil
        // A scanned room must keep tracking or its coordinates are lost. Home pauses it.
        if !coordinator.keepsRunning { view.session.pause() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject {
        let controller: ARPreviewController
        var layout: WallLayout?
        var keepsRunning = false
        init(controller: ARPreviewController) { self.controller = controller }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let view = g.view else { return }
            controller.handleTap(at: g.location(in: view), layout: layout)
        }
    }
}
#endif
