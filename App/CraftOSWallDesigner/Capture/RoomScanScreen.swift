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
            RoomCaptureRepresentable(finishRequested: phase != .scanning) { result in
                phase = .finished
                switch result {
                case .success(let room):
                    let walls = RoomPlanImport.walls(from: room)
                    session.walls = walls
                    if walls.isEmpty { errorText = "No walls found. Try scanning again more slowly." }
                    else { path.append(.pickWall) }
                case .failure(let error):
                    errorText = error.localizedDescription
                }
            }
            .id(scanID)   // a new id starts a fresh capture
            .ignoresSafeArea()
            #else
            Text("Scanning needs a LiDAR device.").padding()
            #endif

            VStack(spacing: 12) {
                if let e = errorText { Text(e).font(.footnote).padding(8).background(.thinMaterial, in: .rect(cornerRadius: 8)) }
                Button(buttonTitle) {
                    if phase == .finished {
                        errorText = nil
                        scanID += 1
                        phase = .scanning
                    } else {
                        phase = .processing
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(phase == .processing)
            }
            .padding(.bottom, 30)
        }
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
    var onResult: (Result<CapturedRoom, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onResult: onResult) }

    func makeUIView(context: Context) -> RoomCaptureView {
        let view = RoomCaptureView(frame: .zero)
        view.delegate = context.coordinator
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: RoomCaptureView, context: Context) {
        if finishRequested && !context.coordinator.stopped {
            context.coordinator.stopped = true
            view.captureSession.stop()
        }
    }

    static func dismantleUIView(_ view: RoomCaptureView, coordinator: Coordinator) {
        // Leaving the screen discards the scan, so a late result must not navigate.
        coordinator.onResult = { _ in }
        if !coordinator.stopped { view.captureSession.stop() }
    }

    // NSCoding needs a stable Objective-C name for a nested class.
    @objc(CraftOSRoomCaptureCoordinator)
    final class Coordinator: NSObject, RoomCaptureViewDelegate {
        var onResult: (Result<CapturedRoom, Error>) -> Void
        weak var view: RoomCaptureView?
        var stopped = false

        init(onResult: @escaping (Result<CapturedRoom, Error>) -> Void) { self.onResult = onResult }

        // RoomCaptureViewDelegate inherits NSCoding.
        required init?(coder: NSCoder) { fatalError("not used") }
        func encode(with coder: NSCoder) {}

        func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

        func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
            if let error { onResult(.failure(error)) } else { onResult(.success(processedResult)) }
        }
    }
}
#endif
