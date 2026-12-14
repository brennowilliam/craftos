import SwiftUI
#if !targetEnvironment(simulator)
import ARKit
import RealityKit

/// Runs AR in several setups, one after another, and counts what each one detects. Shows whether
/// poor tracking comes from the app's own setup, one camera format, or the phone. Saves no images.
struct ARCheckScreen: View {
    @State private var check = ARCheck()

    var body: some View {
        ZStack(alignment: .bottom) {
            ARCheckView(check: check).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 6) {
                Text(check.headline).font(.callout.bold())
                ForEach(check.results, id: \.self) { Text($0).font(.caption2.monospaced()) }
            }
            .padding(12).background(.thinMaterial, in: .rect(cornerRadius: 10))
            .padding(.horizontal, 12).padding(.bottom, 24)
        }
        .navigationTitle("AR check")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ARCheckView: UIViewRepresentable {
    let check: ARCheck

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        ARHub.shared.pause()
        DispatchQueue.main.async { check.start(in: view) }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.check.stop() }
    func makeCoordinator() -> Coordinator { Coordinator(check: check) }

    final class Coordinator {
        let check: ARCheck
        init(check: ARCheck) { self.check = check }
    }
}

@Observable
final class ARCheck: NSObject {
    var headline = "Starting…"
    var results: [String] = []

    private struct Setup {
        var name: String
        /// Nil lets RealityKit configure everything itself.
        var configuration: ARWorldTrackingConfiguration?
    }

    @ObservationIgnored private let secondsEach = 10.0
    @ObservationIgnored private weak var container: UIView?
    @ObservationIgnored private var arView: ARView?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var setups: [Setup] = []
    @ObservationIgnored private var current = 0
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var points: [Int] = []
    @ObservationIgnored private var planes = 0
    @ObservationIgnored private var mesh = 0
    @ObservationIgnored private var normalFrames = 0
    @ObservationIgnored private var frames = 0

    func start(in view: UIView) {
        container = view
        setups = Self.makeSetups()
        results = []
        current = 0
        DebugLog.write("AR check: \(setups.count) setups")
        begin()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        arView?.session.pause()
        arView?.removeFromSuperview(); arView = nil
    }

    private static func makeSetups() -> [Setup] {
        func plain(_ format: ARConfiguration.VideoFormat? = nil) -> ARWorldTrackingConfiguration {
            let c = ARWorldTrackingConfiguration()
            c.planeDetection = [.horizontal, .vertical]
            if let format { c.videoFormat = format }
            return c
        }
        let withMesh = plain()
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) { withMesh.sceneReconstruction = .mesh }
        let ours = plain()
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) { ours.sceneReconstruction = .mesh }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) { ours.frameSemantics.insert(.sceneDepth) }

        var out = [Setup(name: "Apple default"), Setup(name: "planes only", configuration: plain()),
                   Setup(name: "planes+mesh", configuration: withMesh), Setup(name: "this app", configuration: ours)]
        for f in ARWorldTrackingConfiguration.supportedVideoFormats {
            let lens = f.captureDeviceType == .builtInUltraWideCamera ? "0.5x" : "1x"
            out.append(Setup(name: "\(lens) \(Int(f.imageResolution.width))x\(Int(f.imageResolution.height)) \(f.framesPerSecond)fps",
                             configuration: plain(f)))
        }
        return out
    }

    private func begin() {
        guard let container else { return }
        arView?.session.pause()
        arView?.removeFromSuperview()
        let setup = setups[current]
        let view = ARView(frame: container.bounds, cameraMode: .ar, automaticallyConfigureSession: setup.configuration == nil)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(view)
        if let c = setup.configuration { view.session.run(c, options: [.resetTracking, .removeExistingAnchors]) }
        arView = view
        began = Date()
        points = []; planes = 0; mesh = 0; normalFrames = 0; frames = 0
        headline = "Test \(current + 1) of \(setups.count). Keep sweeping slowly over the wall, floor and furniture."
    }

    private func tick() {
        if let frame = arView?.session.currentFrame {
            frames += 1
            if case .normal = frame.camera.trackingState { normalFrames += 1 }
            points.append(frame.rawFeaturePoints?.points.count ?? 0)
            planes = max(planes, frame.anchors.filter { $0 is ARPlaneAnchor }.count)
            mesh = max(mesh, frame.anchors.filter { $0 is ARMeshAnchor }.count)
        }
        guard Date().timeIntervalSince(began) >= secondsEach else { return }
        let sorted = points.sorted()
        let typical = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        let line = "\(setups[current].name): points \(typical) (max \(sorted.last ?? 0)), planes \(planes), mesh \(mesh)"
        results.append(line)
        DebugLog.write("AR check \(line), tracking ok \(normalFrames)/\(frames)")
        current += 1
        if current < setups.count { begin() } else {
            stop()
            headline = "Done. You can go back."
            DebugLog.write("AR check finished")
        }
    }
}
#endif
