import SwiftUI
import CraftCore
#if canImport(RoomPlan)
import RoomPlan
#endif

/// Full-screen RoomPlan capture. When the scan finishes, its walls become WallSpecs.
struct RoomScanScreen: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session
    @State private var phase: Phase = .scanning
    @State private var scanID = 0
    @State private var errorText: String?
    @State private var wallsFound = 0

    private enum Phase { case scanning, processing, finished }

    static var isSupported: Bool {
        #if canImport(RoomPlan) && !targetEnvironment(simulator)
        return RoomCaptureSession.isSupported
        #else
        return false
        #endif
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            #if canImport(RoomPlan) && !targetEnvironment(simulator)
            RoomCaptureRepresentable(finishRequested: phase != .scanning, onWalls: { wallsFound = $0 }) { result in
                phase = .finished
                switch result {
                case .success(let room):
                    let camera = ARHub.shared.session.currentFrame?.camera.transform.columns.3
                    let viewer = camera.map { SIMD3<Float>($0.x, $0.y, $0.z) }
                    let walls = RoomPlanImport.walls(from: room, viewer: viewer)
                    session.walls = walls.map(\.spec)
                    session.scannedPlacements = Dictionary(uniqueKeysWithValues: walls.map { ($0.spec.id, $0.placement) })
                    DebugLog.write("scan: \(walls.count) walls, viewer \(viewer.map(DebugLog.text) ?? "unknown")")
                    for w in walls {
                        let p = w.placement.columns.3
                        DebugLog.write("  \(w.spec.id) \(w.spec.width.value.formattedFeetInches()) x \(w.spec.height.value.formattedFeetInches()) at \(DebugLog.text(SIMD3(p.x, p.y, p.z)))")
                    }
                    if walls.isEmpty { errorText = "No walls found. Scan again, or measure just one wall." }
                    else { path.append(.pickWall) }
                case .failure(let error):
                    errorText = error.localizedDescription
                    DebugLog.write("scan failed: \(error)")
                }
            }
            .id(scanID)   // a new id starts a fresh capture
            .ignoresSafeArea()
            #else
            Text("Scanning needs a LiDAR device.").padding()
            #endif

            VStack(spacing: 12) {
                if let e = errorText { Text(e).font(.footnote).padding(8).background(.thinMaterial, in: .rect(cornerRadius: 8)) }
                if phase == .scanning {
                    Text(wallsFound == 0
                         ? "No walls found yet. Walk along the wall and sweep slowly across its corners, the floor and the next wall."
                         : "Walls found: \(wallsFound). Keep going until your wall is outlined, then tap Done.")
                        .font(.subheadline).multilineTextAlignment(.center)
                        .padding(14).background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
                }
                if wallsFound == 0 && phase != .processing {
                    Button("Measure one wall instead") {
                        DebugLog.write("switched from scan to tapping")
                        session.startTappedWall()
                        path = [.design, .ar]
                    }
                    .font(.subheadline.weight(.semibold)).hudPill()
                }
                Button(buttonTitle) {
                    if phase == .finished {
                        errorText = nil
                        wallsFound = 0
                        scanID += 1
                        phase = .scanning
                    } else {
                        phase = .processing
                    }
                }
                .buttonStyle(PrimaryButtonStyle.overCamera)
                .disabled(phase == .processing || (phase == .scanning && wallsFound == 0))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .hidesTabBar()
        .navigationTitle("Scan")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var buttonTitle: String {
        switch phase {
        case .scanning: return "Done scanning"
        case .processing: return "Processing…"
        case .finished: return "Scan again"
        }
    }
}

#if canImport(RoomPlan) && !targetEnvironment(simulator)
struct RoomCaptureRepresentable: UIViewRepresentable {
    let finishRequested: Bool
    var onWalls: (Int) -> Void
    var onResult: (Result<CapturedRoom, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onWalls: onWalls, onResult: onResult) }

    func makeUIView(context: Context) -> RoomCaptureView {
        let view = RoomCaptureView(frame: .zero, arSession: ARHub.shared.makeFreshSession())
        view.delegate = context.coordinator
        view.captureSession.delegate = context.coordinator
        DebugLog.write("scan started")
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: RoomCaptureView, context: Context) {
        if finishRequested && !context.coordinator.stopped {
            context.coordinator.stopped = true
            // Keep tracking, so the AR preview can put the trim where the scan found the wall.
            view.captureSession.stop(pauseARSession: false)
        }
    }

    static func dismantleUIView(_ view: RoomCaptureView, coordinator: Coordinator) {
        // Leaving the screen discards the scan, so a late result must not navigate.
        coordinator.onResult = { _ in }
        coordinator.onWalls = { _ in }
        if !coordinator.stopped { view.captureSession.stop() }
    }

    // NSCoding needs a stable Objective-C name for a nested class.
    @objc(CraftOSRoomCaptureCoordinator)
    final class Coordinator: NSObject, RoomCaptureViewDelegate, RoomCaptureSessionDelegate {
        var onWalls: (Int) -> Void
        var onResult: (Result<CapturedRoom, Error>) -> Void
        /// Latest live result that had walls. The final pass can drop a wall seen on its own.
        private var liveRoom: CapturedRoom?
        private var liveWalls = 0
        weak var view: RoomCaptureView?
        var stopped = false

        init(onWalls: @escaping (Int) -> Void, onResult: @escaping (Result<CapturedRoom, Error>) -> Void) {
            self.onWalls = onWalls
            self.onResult = onResult
        }

        func captureSession(_ session: RoomCaptureSession, didUpdate room: CapturedRoom) {
            DispatchQueue.main.async {
                if !room.walls.isEmpty { self.liveRoom = room }
                guard room.walls.count != self.liveWalls else { return }
                self.liveWalls = room.walls.count
                DebugLog.write("scan sees \(room.walls.count) walls")
                self.onWalls(room.walls.count)
            }
        }

        func captureSession(_ session: RoomCaptureSession, didProvide instruction: RoomCaptureSession.Instruction) {
            DebugLog.write("scan hint: \(instruction)")
        }

        func captureSession(_ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: Error?) {
            DebugLog.write("scan ended, error: \(error.map { "\($0)" } ?? "none")")
        }

        // RoomCaptureViewDelegate inherits NSCoding.
        required init?(coder: NSCoder) { fatalError("not used") }
        func encode(with coder: NSCoder) {}

        func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

        func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
            ARHub.shared.takeOver()
            DebugLog.write("final result: \(processedResult.walls.count) walls, last live: \(liveRoom?.walls.count ?? 0), error: \(error.map { "\($0)" } ?? "none")")
            if !processedResult.walls.isEmpty { onResult(.success(processedResult)) }
            else if let liveRoom { onResult(.success(liveRoom)) }
            else if let error { onResult(.failure(error)) }
            else { onResult(.success(processedResult)) }
        }
    }
}
#endif
