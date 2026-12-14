import SwiftUI
import ARKit
import RealityKit
import CraftCore
import WallPanelEngine

/// Shows the layout on the real wall. A scanned wall appears by itself, because the preview keeps
/// using the scan's AR session. For other walls, or to place it again, the user taps the wall near its left and right corners to
/// anchor it. Then they can tap outlets or run detection. The taps only need to be on the wall: the
/// floor height and, where the LiDAR mesh shows them, the true corners are worked out from the scan.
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
                            onSpan: session.isMeasuringByTaps ? { session.wall.width = Measured($0, source: .arTap) } : nil) { obstruction in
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
        .navigationTitle("AR preview")
        .navigationBarTitleDisplayMode(.inline)
    }
    #endif
}

#if !targetEnvironment(simulator)

@Observable
final class ARPreviewController {
    static let firstInstruction = "Point at the wall and move slowly. Then tap the wall near its left corner, a little above the baseboard."

    var instruction = ARPreviewController.firstInstruction
    var isPlaced = false
    var placedFromScan = false
    /// What AR sees right now, shown on screen so a screenshot explains a failure.
    var status = "starting…"
    var isMapping = false
    var outletMode = false
    /// Corner-to-corner width. Only set when both real corners were found, not just tapped near.
    var measuredWidth: Length?

    @ObservationIgnored weak var arView: ARView?
    @ObservationIgnored var onObstruction: ((Obstruction) -> Void)?
    /// Set when the taps measure the wall, instead of placing a wall of known width.
    @ObservationIgnored var onSpan: ((Length) -> Void)?
    @ObservationIgnored private var leftTap: SIMD3<Float>?
    @ObservationIgnored private var markers: [AnchorEntity] = []
    @ObservationIgnored private var anchor: AnchorEntity?
    @ObservationIgnored private var wallTransform: simd_float4x4?
    @ObservationIgnored private var floorFound = false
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
        anchor = nil; wallTransform = nil; leftTap = nil; lastLayout = nil
        floorFound = false
        isPlaced = false; placedFromScan = false; isMapping = false; outletMode = false; measuredWidth = nil
        instruction = Self.firstInstruction
    }

    /// Puts the layout where the room scan found this wall.
    func placeFromScan(_ t: simd_float4x4, layout: WallLayout?) {
        reset()
        wallTransform = t
        floorFound = true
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
        if isPlaced {
            if outletMode { markOutlet(at: point, layout: layout) }
        } else {
            isMapping = true
            placeCorner(at: point, layout: layout, attemptsLeft: 5, generation: generation)
        }
    }

    /// The mesh fills in as the phone looks around, so retry for about a second before giving up.
    private func placeCorner(at point: CGPoint, layout: WallLayout?, attemptsLeft: Int, generation: Int) {
        guard generation == self.generation else { return }
        guard let world = surfacePoint(at: point) else {
            if attemptsLeft > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.placeCorner(at: point, layout: layout, attemptsLeft: attemptsLeft - 1, generation: generation)
                }
            } else {
                isMapping = false
                instruction = trackingHint()
                DebugLog.write("tap missed: \(instruction)")
            }
            return
        }
        isMapping = false
        if let left = leftTap {
            DebugLog.write("right tap \(DebugLog.text(world)) via \(lastTap)")
            placeWall(left: left, right: world, layout: layout)
        } else {
            DebugLog.write("left tap \(DebugLog.text(world)) via \(lastTap)")
            leftTap = world
            addMarker(at: world)
            instruction = "Got the left side. Now tap the wall near its right corner."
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
        if let hit = arView.raycast(from: point, allowing: .estimatedPlane, alignment: .any).first { lastTap = "estimate"; return position(hit) }
        if let hit = arView.raycast(from: point, allowing: .existingPlaneInfinite, alignment: .vertical).first {
            let p = position(hit)
            if simd_distance(ray.origin, p) < 10 { lastTap = "far wall"; return p }
        }
        if let p = depthPoint(at: point, ray: ray) { lastTap = "depth"; return p }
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

    /// Drops the layout to the floor if the floor is only found after the wall was placed.
    func anchorsChanged() {
        guard isPlaced, !floorFound, var t = wallTransform, let y = floorHeight(below: lowestTapY) else { return }
        floorFound = true
        t.columns.3.y = y
        wallTransform = t
        anchor?.transform = Transform(matrix: t)
        instruction = Self.placedInstruction
    }

    static let placedInstruction = "Here's your wall. Toggle Tap outlets to mark outlets and switches."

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

    private func placeWall(left: SIMD3<Float>, right: SIMD3<Float>, layout: WallLayout?) {
        var along = right - left
        along.y = 0
        let tapped = simd_length(along)
        guard tapped > 0.3 else {
            instruction = "Those taps are too close together. Tap the wall near its right corner."
            return
        }
        addMarker(at: right)
        let x = along / tapped
        let y = SIMD3<Float>(0, 1, 0)
        let z = simd_cross(x, y)   // points into the room

        // Look sideways along the wall, 4" off its face, for the walls that form the corners.
        let off = z * 0.1
        let leftGap = meshHit(from: left + off, direction: -x, length: 0.6).map { simd_dot(left - $0, x) }
        let rightGap = meshHit(from: right + off, direction: x, length: 0.6).map { simd_dot($0 - right, x) }
        let span = tapped + (leftGap ?? 0) + (rightGap ?? 0)

        // Start the layout at a real corner if one was found, otherwise centre it between the taps.
        let designWidth = onSpan != nil ? span : layout.map { Float($0.wall.width.meters) } ?? span
        let start: Float
        if onSpan != nil || leftGap != nil { start = -(leftGap ?? 0) }
        else if let rightGap { start = tapped + rightGap - designWidth }
        else { start = (tapped - designWidth) / 2 }

        lowestTapY = min(left.y, right.y)
        let floor = floorHeight(below: lowestTapY)
        floorFound = floor != nil
        let origin = left + x * start
        var t = matrix_identity_float4x4
        t.columns.0 = SIMD4(x, 0)
        t.columns.1 = SIMD4(y, 0)
        t.columns.2 = SIMD4(z, 0)
        t.columns.3 = SIMD4(origin.x, floor ?? lowestTapY, origin.z, 1)
        wallTransform = t
        measuredWidth = leftGap != nil && rightGap != nil ? .meters(Double(span)) : nil

        let a = AnchorEntity(world: t)
        arView?.scene.addAnchor(a)
        anchor = a
        isPlaced = true
        DebugLog.write("placed by taps: left \(DebugLog.text(left)) right \(DebugLog.text(right)) gaps \(leftGap ?? -1) \(rightGap ?? -1) floor \(floor ?? -99) design \(designWidth)")
        if !floorFound {
            instruction = "Point the phone at the floor by this wall so the layout can drop into place."
        } else if abs(span - designWidth) > max(0.3, designWidth * 0.15) {
            let design = Length.meters(Double(designWidth)).formattedFeetInches(denominator: 2)
            let seen = Length.meters(Double(span)).formattedFeetInches(denominator: 2)
            instruction = "The design is \(design) wide but your taps span about \(seen). If that's wrong, Reset and tap nearer the corners."
        } else {
            instruction = Self.placedInstruction
        }
        render(layout, force: true)
        onSpan?(.meters(Double(span)))   // updates the design, which renders again at the real width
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
        guard let anchor, let layout else { return }
        if !force, layout == lastLayout { return }
        lastLayout = layout
        anchor.children.removeAll()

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
    let onSpan: ((Length) -> Void)?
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
        hub.onAnchors = { [weak controller] in controller?.anchorsChanged() }
        hub.onFrame = { [weak controller] in controller?.update($0) }
        hub.takeOver()
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) { config.frameSemantics.insert(.sceneDepth) }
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
        controller.onSpan = onSpan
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
        controller.onSpan = onSpan
        controller.render(layout)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        ARHub.shared.onAnchors = nil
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
