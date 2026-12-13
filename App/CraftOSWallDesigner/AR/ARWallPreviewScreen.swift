import SwiftUI
import ARKit
import RealityKit
import CraftCore
import WallPanelEngine

/// Shows the layout on the real wall. The user taps the wall's bottom-left and bottom-right
/// corners (where wall meets floor) to anchor it, then can tap outlets or run detection.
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
            ARViewContainer(controller: controller, layout: session.layout) { obstruction in
                session.addObstruction(obstruction)
            }
            .ignoresSafeArea()

            VStack(spacing: 10) {
                Text(controller.instruction)
                    .font(.callout).multilineTextAlignment(.center)
                    .padding(10).background(.thinMaterial, in: .rect(cornerRadius: 10))
                if let w = controller.measuredWidth {
                    Button("Use AR width \(w.formattedFeetInches(denominator: 8))") {
                        session.wall.width = Measured(w, source: .arTap)
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
                HStack {
                    Button("Reset") { controller.reset() }
                    Toggle("Tap outlets", isOn: $controller.outletMode).toggleStyle(.button)
                        .disabled(!controller.isPlaced)
                    Button("Detect") { controller.detectOutlets() }
                        .disabled(!controller.isPlaced)
                }
                .buttonStyle(.borderedProminent)
            }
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
    var instruction = "Tap the bottom-left corner of the wall, where it meets the floor."
    var isPlaced = false
    var outletMode = false
    var measuredWidth: Length?

    @ObservationIgnored weak var arView: ARView?
    @ObservationIgnored var onObstruction: ((Obstruction) -> Void)?
    @ObservationIgnored private var leftCorner: SIMD3<Float>?
    @ObservationIgnored private var anchor: AnchorEntity?
    @ObservationIgnored private var wallTransform: simd_float4x4?
    @ObservationIgnored private var lastLayout: WallLayout?
    @ObservationIgnored private var obstructionCounter = 0

    func reset() {
        if let anchor { arView?.scene.removeAnchor(anchor) }
        anchor = nil; wallTransform = nil; leftCorner = nil; lastLayout = nil
        isPlaced = false; outletMode = false; measuredWidth = nil
        instruction = "Tap the bottom-left corner of the wall, where it meets the floor."
    }

    func handleTap(at point: CGPoint, layout: WallLayout?) {
        guard let arView, let hit = arView.raycast(from: point, allowing: .estimatedPlane, alignment: .any).first else {
            instruction = "Couldn't find a surface there. Move the phone slowly to let it map the wall."
            return
        }
        let world = SIMD3<Float>(hit.worldTransform.columns.3.x, hit.worldTransform.columns.3.y, hit.worldTransform.columns.3.z)

        if !isPlaced {
            if let left = leftCorner {
                placeWall(left: left, right: world, layout: layout)
            } else {
                leftCorner = world
                instruction = "Now tap the bottom-right corner."
            }
            return
        }
        if outletMode, let p = wallPoint(world) {
            obstructionCounter += 1
            onObstruction?(Obstruction(id: "T\(obstructionCounter)", kind: .outlet, centerX: p.x, centerY: p.y,
                                       detectedBy: .manual, confirmed: true))
        }
    }

    private func placeWall(left: SIMD3<Float>, right: SIMD3<Float>, layout: WallLayout?) {
        var along = right - left
        along.y = 0
        let width = simd_length(along)
        guard width > 0.3 else {
            instruction = "Those corners are too close. Tap the bottom-right corner again."
            return
        }
        let x = along / width
        let y = SIMD3<Float>(0, 1, 0)
        let z = simd_cross(x, y)
        let floorY = min(left.y, right.y)
        var t = matrix_identity_float4x4
        t.columns.0 = SIMD4(x, 0)
        t.columns.1 = SIMD4(y, 0)
        t.columns.2 = SIMD4(z, 0)
        t.columns.3 = SIMD4(left.x, floorY, left.z, 1)
        wallTransform = t
        measuredWidth = .meters(Double(width))

        let a = AnchorEntity(world: t)
        arView?.scene.addAnchor(a)
        anchor = a
        isPlaced = true
        instruction = "Here's your wall. Toggle Tap outlets to mark outlets and switches."
        render(layout, force: true)
    }

    /// World point -> wall coordinates (inches from bottom-left).
    private func wallPoint(_ world: SIMD3<Float>) -> (x: Length, y: Length)? {
        guard let t = wallTransform else { return nil }
        let local = t.inverse * SIMD4(world, 1)
        return (.meters(Double(local.x)), .meters(Double(local.y)))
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
            guard let self, let arView = self.arView else { return }
            var found = 0
            for d in detections {
                // Vision: origin bottom-left. Image-normalized top-left -> view-normalized -> points.
                let imagePoint = CGPoint(x: d.boundingBox.midX, y: 1 - d.boundingBox.midY)
                let v = imagePoint.applying(toView)
                let screen = CGPoint(x: v.x * viewport.width, y: v.y * viewport.height)
                guard let hit = arView.raycast(from: screen, allowing: .estimatedPlane, alignment: .vertical).first,
                      let p = self.wallPoint(SIMD3(hit.worldTransform.columns.3.x, hit.worldTransform.columns.3.y, hit.worldTransform.columns.3.z))
                else { continue }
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
    let onObstruction: (Obstruction) -> Void

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero)
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh   // LiDAR: better raycasts on blank walls
        }
        view.session.run(config)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:))))
        controller.arView = view
        controller.onObstruction = onObstruction
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.layout = layout
        controller.onObstruction = onObstruction
        controller.render(layout)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        view.session.pause()
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject {
        let controller: ARPreviewController
        var layout: WallLayout?
        init(controller: ARPreviewController) { self.controller = controller }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let view = g.view else { return }
            controller.handleTap(at: g.location(in: view), layout: layout)
        }
    }
}
#endif
