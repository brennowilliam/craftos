import SwiftUI
import ARKit
import Combine
import RealityKit
import CraftCore
import WallPanelEngine

/// Shows the layout on the real wall. A scanned wall appears by itself, because the preview keeps
/// using the scan's AR session. For other walls, or to place it again, the user aims a fixed
/// crosshair, as in Apple's Measure app, and adds the left edge, right edge, floor line and, when
/// measuring a new wall, ceiling line. The live reading shows what will be added.
struct ARWallPreviewScreen: View {
    @Environment(DesignSession.self) private var session
    #if !targetEnvironment(simulator)
    @State private var controller = ARPreviewController()
    @State private var asksWidth = false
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
                Text(controller.instruction)
                    .font(.callout).multilineTextAlignment(.center)
                    .padding(10).background(.thinMaterial, in: .rect(cornerRadius: 10))
                if let w = controller.measuredWidth, !session.isMeasuringByTaps {
                    Button("Use AR width \(w.formattedFeetInches(denominator: 8))") {
                        session.wall.width = Measured(w, source: .arTap)
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
                if controller.isPlaced && !controller.placedFromScan {
                    Text("\(session.wall.width.value.formattedFeetInches(denominator: 2)) wide × \(session.wall.height.value.formattedFeetInches(denominator: 2)) high")
                        .font(.title3.bold().monospacedDigit())
                        .padding(8).background(.thinMaterial, in: .rect(cornerRadius: 10))
                    Button("Wrong size? Enter the real width") { asksWidth = true }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
                if controller.step != .done {
                    Button { controller.addPoint(layout: session.layout) } label: {
                        Label("Add point", systemImage: "plus.circle.fill").font(.title3.bold()).padding(.horizontal, 20).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
                if controller.step == .ceiling {
                    Button("Skip: keep \(session.wall.height.value.formattedFeetInches(denominator: 2)) high") {
                        controller.finish(height: nil, layout: session.layout)
                    }
                    .buttonStyle(.bordered).background(.thinMaterial, in: .capsule)
                }
                HStack {
                    if controller.placedFromScan {
                        Button("Measure it again") { controller.reset() }
                    } else {
                        Button("Reset") { controller.reset() }
                        if let scanned = session.scannedPlacement {
                            Button("Use scan") { controller.placeFromScan(scanned, layout: session.layout) }
                        }
                    }
                    if controller.isPlaced {
                        Toggle("Tap outlets", isOn: $controller.outletMode).toggleStyle(.button)
                        Button("Detect") { controller.detectOutlets() }
                    }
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
        .sheet(isPresented: $asksWidth) {
            RealWidthEntry(current: session.wall.width.value) { width in
                asksWidth = false
                guard controller.correct(width: width) else { return }
                if session.isMeasuringByTaps {
                    session.setTappedWall(width: width, height: controller.correctedHeight, widthIsTaped: true)
                } else {
                    session.wall.width = Measured(width, source: .tape, status: .verified)
                }
            }
            .presentationDetents([.medium])
        }
        .navigationTitle("AR preview")
        .navigationBarTitleDisplayMode(.inline)
    }
    #endif
}

/// Asks for one real measurement to correct the AR placement.
struct RealWidthEntry: View {
    let current: Length
    let onSave: (Length) -> Void
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Real wall width") { LengthField(title: "Width", text: $text) }
                Section {
                    Text("Measure between the same two edges you aimed at. The app measured \(current.formattedFeetInches(denominator: 2)). It uses your number to correct the position and the height too.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fix size") { if let v = try? Length(parsing: text) { onSave(v) } }
                        .disabled((try? Length(parsing: text)) == nil)
                }
            }
        }
    }
}

#if !targetEnvironment(simulator)

@Observable
final class ARPreviewController {
    enum Step { case left, right, floor, ceiling, done }

    static let firstInstruction = "Put the crosshair on the wall's left edge, then tap Add point."

    var instruction = ARPreviewController.firstInstruction
    var step: Step = .left
    var isPlaced = false
    var placedFromScan = false
    /// What AR sees right now, shown on screen so a screenshot explains a failure.
    var status = "starting…"
    var outletMode = false
    /// Off until the user asks for it: the photos show their home.
    var savesPhotos = false {
        didSet { if savesPhotos && !oldValue { DebugCapture.startRecording() } }
    }
    /// Distance between the left and right edge taps.
    var measuredWidth: Length?

    @ObservationIgnored weak var arView: ARView?
    /// Drawn with UIKit and updated directly, so live readings never re-render the SwiftUI screen.
    @ObservationIgnored weak var crosshair: CrosshairView?
    @ObservationIgnored private var samples: [SIMD3<Float>] = []
    @ObservationIgnored private var lastAim = Date.distantPast
    @ObservationIgnored var onObstruction: ((Obstruction) -> Void)?
    /// Set when the taps measure the wall (width, height), instead of placing a wall of known size.
    @ObservationIgnored var onMeasured: ((Length, Length?) -> Void)?
    @ObservationIgnored private var leftTap: Tap?
    @ObservationIgnored private var plane: WallPlane?
    /// Sight lines of the added points, kept so a real width can correct the placement later.
    @ObservationIgnored private var leftRay: Ray3?
    @ObservationIgnored private var rightRay: Ray3?
    @ObservationIgnored private var floorRay: Ray3?
    @ObservationIgnored private var ceilingRay: Ray3?
    /// The same two edges according to ARKit's own raycast, to compare with LiDAR.
    @ObservationIgnored private var raycastEdges: [SIMD3<Float>?] = []
    @ObservationIgnored private var comparison = ""
    @ObservationIgnored private(set) var correctedHeight: Length?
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
    /// Changes on reset so delayed work from before it is dropped.
    @ObservationIgnored private var generation = 0

    func reset() {
        generation += 1
        if let anchor { arView?.scene.removeAnchor(anchor) }
        markers.forEach { arView?.scene.removeAnchor($0) }
        markers = []
        anchor = nil; wallTransform = nil; leftTap = nil; plane = nil; span = 0; lastLayout = nil
        raycastEdges = []; comparison = ""
        leftRay = nil; rightRay = nil; floorRay = nil; ceilingRay = nil
        step = .left
        samples = []
        showSensing(true)
        isPlaced = false; placedFromScan = false; outletMode = false; measuredWidth = nil
        instruction = Self.firstInstruction
    }

    /// Puts the layout where the room scan found this wall.
    func placeFromScan(_ t: simd_float4x4, layout: WallLayout?) {
        reset()
        wallTransform = t
        step = .done
        showSensing(false)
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
        let points = frame.rawFeaturePoints?.points.count ?? 0
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? "PHONE HOT · " : ""
        let placed = placedFromScan ? "scan" : (isPlaced ? "taps" : "no")
        let new = "\(hot)\(tracking) · walls \(vertical) floors \(planes.count - vertical) points \(points / 10 * 10)+ · placed: \(placed) · via: \(lastTap)\(comparison)"
        guard new != status else { return }
        status = new
        let c = frame.camera.transform.columns.3
        DebugLog.write("\(new) · camera \(DebugLog.text(SIMD3(c.x, c.y, c.z)))")
    }

    func handleTap(at point: CGPoint, layout: WallLayout?) {
        if step == .done, outletMode { markOutlet(at: point, layout: layout) }
    }

    /// Shows the points and planes AR has found while measuring, so a lost wall is visible.
    private func showSensing(_ on: Bool) {
        arView?.debugOptions = on ? [.showFeaturePoints, .showAnchorGeometry] : []
        crosshair?.isHidden = !on
    }

    private var aimPoint: CGPoint {
        guard let b = arView?.bounds else { return .zero }
        return CGPoint(x: b.midX, y: b.midY)
    }

    private static func text(_ meters: Float) -> String { Length.meters(Double(meters)).formattedFeetInches(denominator: 2) }

    /// Runs with the display to keep the crosshair reading live.
    func aim() {
        guard step != .done, let crosshair, Date().timeIntervalSince(lastAim) > 0.1 else { return }
        lastAim = Date()
        switch step {
        case .left, .right:
            guard let p = surfacePoint(at: aimPoint), let ray = ray(at: aimPoint) else {
                samples = []
                crosshair.show("No reading here", good: false)
                return
            }
            samples = Array((samples + [p]).suffix(6))
            let away = "\(Self.text(simd_distance(ray.origin, p))) away"
            if let left = leftTap?.world {
                let width = simd_length(SIMD2(p.x - left.x, p.z - left.z))
                crosshair.show("Width \(Self.text(width)) · \(away)", good: isSteady)
            } else {
                crosshair.show(away, good: isSteady)
            }
        case .floor:
            if let ray = ray(at: aimPoint), let p = plane?.hit(ray) {
                crosshair.show("Floor \(Self.text(ray.origin.y - p.y)) below phone", good: true)
            } else { crosshair.show("Aim at the wall", good: false) }
        case .ceiling:
            if let ray = ray(at: aimPoint), let p = plane?.hit(ray), let t = wallTransform {
                crosshair.show("Height \(Self.text(p.y - t.columns.3.y))", good: true)
            } else { crosshair.show("Aim at the wall", good: false) }
        case .done: break
        }
    }

    private var averageAim: SIMD3<Float>? {
        samples.isEmpty ? nil : samples.reduce(.zero, +) / Float(samples.count)
    }

    /// Several readings in a row that agree.
    private var isSteady: Bool {
        guard samples.count >= 4, let mean = averageAim else { return false }
        return samples.allSatisfy { simd_distance($0, mean) < 0.05 }
    }

    func addPoint(layout: WallLayout?) {
        switch step {
        case .left, .right: addEdge(layout: layout)
        case .floor: setFloor(at: aimPoint, layout: layout)
        case .ceiling: setCeiling(at: aimPoint, layout: layout)
        case .done: break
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

    private func addEdge(layout: WallLayout?) {
        guard let world = averageAim, let ray = ray(at: aimPoint) else {
            instruction = trackingHint()
            DebugLog.write("no reading: \(instruction)")
            return
        }
        guard isSteady else {
            instruction = "The reading is jumping. Hold still until the crosshair turns green, then tap Add point."
            DebugLog.write("unsteady reading via \(lastTap)")
            return
        }
        guard ray.origin.y - world.y < Self.maxPhoneHeight else {
            instruction = "That reading is below any possible floor, so it's wrong. Move a little closer and try again."
            DebugLog.write("rejected \(DebugLog.text(world)) via \(lastTap): \(ray.origin.y - world.y) below phone")
            return
        }
        let frame = arView?.session.currentFrame
        let tap = Tap(world: world, ray: ray, cloud: frame?.depthCloud() ?? [])
        DebugLog.write("\(step) point \(DebugLog.text(world)) via \(lastTap), camera \(DebugLog.text(ray.origin)), depth points \(tap.cloud.count)")
        if let frame { logHealth(frame) }
        compareWithRaycast(world, from: ray.origin)
        capture("\(step)", tap: aimPoint)
        samples = []
        if let left = leftTap {
            placeWall(left: left, right: tap, layout: layout)
        } else {
            leftTap = tap
            addMarker(at: world)
            step = .right
            instruction = "Now put the crosshair on the wall's right edge and tap Add point. Check the live width."
        }
    }

    /// Logs ARKit's estimate next to the reading in use. It is not preferred automatically: with
    /// few tracked points the estimate is often missing or rougher than LiDAR.
    private func compareWithRaycast(_ used: SIMD3<Float>, from camera: SIMD3<Float>) {
        let estimate = arView?.raycast(from: aimPoint, allowing: .estimatedPlane, alignment: .any).first.map {
            SIMD3<Float>($0.worldTransform.columns.3.x, $0.worldTransform.columns.3.y, $0.worldTransform.columns.3.z)
        }
        raycastEdges.append(estimate)
        DebugLog.write(String(format: "distance: used %.2f, raycast %@", simd_distance(camera, used),
                              estimate.map { String(format: "%.2f", simd_distance(camera, $0)) } ?? "none"))
        guard raycastEdges.count == 2, let left = leftTap?.world else { return }
        let lidar = simd_length(SIMD2(used.x - left.x, used.z - left.z))
        var other = "none"
        if let a = raycastEdges[0], let b = raycastEdges[1] { other = Self.text(simd_length(SIMD2(b.x - a.x, b.z - a.z))) }
        comparison = " · width lidar \(Self.text(lidar)) raycast \(other)"
        DebugLog.write("compare\(comparison)")
    }

    /// Nobody holds the phone higher than this above the floor, so a lower point is a bad reading.
    private static let maxPhoneHeight: Float = 2.1

    private func trackingHint() -> String {
        guard let camera = arView?.session.currentFrame?.camera else {
            return "The camera isn't running. Go back and open AR again."
        }
        switch camera.trackingState {
        case .notAvailable, .limited(.initializing):
            return "AR is still starting. Move the phone slowly side to side, then try again."
        case .limited(.relocalizing):
            return "Finding the room again. Point at where you started, then try again."
        case .limited(.insufficientFeatures):
            return "Too dark or too plain to track. Add light, or include furniture or the floor in view, then try again."
        case .limited(.excessiveMotion):
            return "Moving too fast. Hold steadier, then try again."
        default:
            return "No reliable reading there. Aim slightly inside the wall edge, or step closer."
        }
    }

    /// LiDAR distance straight from the current frame. Needs no detected wall or finished mesh.
    private func depthPoint(at point: CGPoint, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> SIMD3<Float>? {
        guard let arView, let frame = arView.session.currentFrame, let scene = frame.sceneDepth,
              let confidence = scene.confidenceMap else { return nil }
        let map = scene.depthMap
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
        // Low-confidence depth can be off by feet, so treat it as no reading.
        CVPixelBufferLockBaseAddress(confidence, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(confidence, .readOnly) }
        guard let levels = CVPixelBufferGetBaseAddress(confidence),
              levels.advanced(by: row * CVPixelBufferGetBytesPerRow(confidence)).assumingMemoryBound(to: UInt8.self)[column] >= 1
        else { return nil }
        let back = frame.camera.transform.columns.2
        let direction = simd_normalize(ray.direction)
        let ahead = simd_dot(direction, -SIMD3<Float>(back.x, back.y, back.z))
        guard depth.isFinite, depth > 0.1, depth < 6, ahead > 0.1 else { return nil }
        return ray.origin + direction * (depth / ahead)   // the map stores distance along the camera axis
    }

    /// Finds the real surface under a screen point: a detected plane, LiDAR depth, then an estimate.
    private func surfacePoint(at point: CGPoint) -> SIMD3<Float>? {
        guard let arView, let ray = arView.ray(through: point) else { lastTap = "no ray"; return nil }
        func position(_ hit: ARRaycastResult) -> SIMD3<Float> {
            SIMD3(hit.worldTransform.columns.3.x, hit.worldTransform.columns.3.y, hit.worldTransform.columns.3.z)
        }
        let depth = depthPoint(at: point, ray: ray)
        if let wall = arView.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .any).first.map(position) {
            // Depth well in front means the plane belongs to something further back.
            if let depth, simd_distance(ray.origin, depth) < simd_distance(ray.origin, wall) - 0.25 { lastTap = "depth"; return depth }
            lastTap = "plane"
            return wall
        }
        if let depth { lastTap = "depth"; return depth }
        if let hit = arView.raycast(from: point, allowing: .estimatedPlane, alignment: .any).first { lastTap = "estimate"; return position(hit) }
        lastTap = "missed"
        return nil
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

    static let placedInstruction = "Here's your wall. The blue outline should match its edges. If it doesn't, Reset and measure again."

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
            instruction = "Those points are too close together. Add the wall's right edge."
            return
        }
        let camera = right.ray.origin
        if simd_dot(camera - wall.point, wall.normal) < 0 { wall.normal = -wall.normal }   // face the room
        let y = SIMD3<Float>(0, 1, 0)
        let x = simd_cross(y, wall.normal)   // left to right, seen from the room
        let a = wall.hit(left.ray) ?? left.world, b = wall.hit(right.ray) ?? right.world
        let along = simd_dot(b - a, x)       // negative if the edges were tapped right to left
        guard abs(along) > 0.3 else {
            instruction = "Those points are too close together. Add the wall's right edge."
            return
        }
        let start = along > 0 ? a : b
        isConfident = fitted != nil
        plane = wall
        leftRay = along > 0 ? left.ray : right.ray
        rightRay = along > 0 ? right.ray : left.ray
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
        DebugLog.write("fit: \(WallPlane.lastFitNote)")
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
            instruction = "Aim down at the line where this wall meets the floor, then tap Add point."
        } else {
            askForCeiling(layout: layout)
        }
    }

    /// Floor and ceiling taps only need the wall surface, so nothing has to be detected there.
    private func setFloor(at point: CGPoint, layout: WallLayout?) {
        guard let plane, var t = wallTransform, let ray = ray(at: point), let p = plane.hit(ray), p.y < lowestTapY + 0.1 else {
            instruction = "Aim lower, right where the wall meets the floor."
            return
        }
        guard ray.origin.y - p.y < Self.maxPhoneHeight else {
            instruction = "That puts the floor \(Self.text(ray.origin.y - p.y)) below the phone, so the wall was read wrong. Tap Reset and measure again from closer."
            DebugLog.write("rejected floor \(ray.origin.y - p.y) below phone")
            return
        }
        capture("floor", tap: point)
        DebugLog.write(String(format: "floor tap y %.2f, %.2f below the edge taps", p.y, lowestTapY - p.y))
        floorRay = ray
        t.columns.3.y = p.y
        wallTransform = t
        anchor?.transform = Transform(matrix: t)
        askForCeiling(layout: layout)
    }

    private func askForCeiling(layout: WallLayout?) {
        guard onMeasured != nil else { finish(height: nil, layout: layout); return }
        step = .ceiling
        instruction = "Tilt up slowly to the line where this wall meets the ceiling, then tap Add point."
    }

    private func setCeiling(at point: CGPoint, layout: WallLayout?) {
        guard let plane, let t = wallTransform, let p = ray(at: point).flatMap({ plane.hit($0) }),
              (1.2...6).contains(p.y - t.columns.3.y) else {
            instruction = "That doesn't look like the ceiling. Aim where this wall meets the ceiling."
            return
        }
        ceilingRay = ray(at: point)
        capture("ceiling", tap: point)
        finish(height: p.y - t.columns.3.y, layout: layout)
    }

    /// Moves the placed wall to the distance where the added edges are `width` apart. False if it
    /// can't fit. `correctedHeight` is set when a ceiling point was added.
    func correct(width: Length) -> Bool {
        let target = Float(width.meters)
        guard let plane, var t = wallTransform, let leftRay, let rightRay,
              let fixed = plane.moved(soThat: leftRay, and: rightRay, span: target), let start = fixed.hit(leftRay) else {
            instruction = "That width doesn't fit the points you added. Reset and measure again."
            DebugLog.write("could not correct width \(span) to \(target)")
            return false
        }
        let floor = floorRay.flatMap { fixed.hit($0)?.y } ?? t.columns.3.y
        let height = ceilingRay.flatMap { fixed.hit($0)?.y }.map { $0 - floor }
        DebugLog.write(String(format: "corrected width %.2f to %.2f, floor %.2f to %.2f, height %.2f", span, target, t.columns.3.y, floor, height ?? -1))
        t.columns.3 = SIMD4(start.x, floor, start.z, 1)
        self.plane = fixed
        wallTransform = t
        anchor?.transform = Transform(matrix: t)
        span = target
        measuredWidth = width
        markers.forEach { arView?.scene.removeAnchor($0) }
        markers = []
        instruction = "Corrected to your width. The blue outline should match the wall now."
        correctedHeight = height.map { .meters(Double($0)) }
        return true
    }

    func finish(height: Float?, layout: WallLayout?) {
        DebugLog.write("placed by taps: width \(span) height \(height.map { "\($0)" } ?? "kept")")
        step = .done
        showSensing(false)
        isPlaced = true
        instruction = isConfident ? Self.placedInstruction
            : "The phone couldn't see this wall clearly, so its size and position may be wrong. Clean the lenses, take the case off, then Reset and measure again."
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.generation == current else { return }
            self.capture("result")
        }
        // A wall with a known width corrects its own placement, unless the points clearly don't match it.
        if onMeasured == nil, let known = layout?.wall.width, (0.6...1.7).contains(Float(known.meters) / span) {
            _ = correct(width: known)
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
            + "depth \(frame.sceneDepth == nil ? "no" : "yes"), planes on \(config.map { !$0.planeDetection.isEmpty } ?? false), "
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

/// Fixed crosshair in the middle of the screen with a live reading. Green means a steady reading.
final class CrosshairView: UIView {
    private let ring = CAShapeLayer()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        ring.fillColor = nil
        ring.lineWidth = 2.5
        layer.addSublayer(ring)
        label.font = .monospacedDigitSystemFont(ofSize: 17, weight: .bold)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        label.layer.cornerRadius = 8
        label.clipsToBounds = true
        addSubview(label)
        show("Move the phone slowly", good: false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let path = UIBezierPath(arcCenter: c, radius: 22, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
            path.move(to: CGPoint(x: c.x + 4 * dx, y: c.y + 4 * dy))
            path.addLine(to: CGPoint(x: c.x + 16 * dx, y: c.y + 16 * dy))
        }
        ring.path = path.cgPath
        let size = label.sizeThatFits(bounds.size)
        label.frame = CGRect(x: c.x - size.width / 2 - 8, y: c.y - 66, width: size.width + 16, height: size.height + 8)
    }

    func show(_ text: String, good: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeColor = (good ? UIColor.systemGreen : .systemRed).cgColor
        CATransaction.commit()
        guard label.text != text else { return }
        label.text = text
        setNeedsLayout()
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
        let crosshair = CrosshairView(frame: view.bounds)
        crosshair.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(crosshair)
        controller.crosshair = crosshair
        view.debugOptions = [.showFeaturePoints, .showAnchorGeometry]
        context.coordinator.updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak controller] _ in controller?.aim() }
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
        coordinator.updates?.cancel()
        // A scanned room must keep tracking or its coordinates are lost. Home pauses it.
        if !coordinator.keepsRunning { view.session.pause() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject {
        let controller: ARPreviewController
        var layout: WallLayout?
        var keepsRunning = false
        var updates: Cancellable?
        init(controller: ARPreviewController) { self.controller = controller }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let view = g.view else { return }
            controller.handleTap(at: g.location(in: view), layout: layout)
        }
    }
}
#endif
