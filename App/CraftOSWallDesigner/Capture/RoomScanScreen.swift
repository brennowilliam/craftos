import SwiftUI
import CraftCore
#if canImport(RoomPlan)
import RoomPlan
#endif

/// Full-screen RoomPlan capture. When the scan finishes, its walls become WallSpecs.
struct RoomScanScreen: View {
    @Binding var path: [Route]
    @Environment(DesignSession.self) private var session
    @State private var finishRequested = false
    @State private var errorText: String?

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
            RoomCaptureRepresentable(finishRequested: $finishRequested) { result in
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
            .ignoresSafeArea()
            #else
            Text("Scanning needs a LiDAR device.").padding()
            #endif

            VStack(spacing: 12) {
                if let e = errorText { Text(e).font(.footnote).padding(8).background(.thinMaterial, in: .rect(cornerRadius: 8)) }
                Button(finishRequested ? "Processing…" : "Done scanning") { finishRequested = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(finishRequested)
            }
            .padding(.bottom, 30)
        }
        .navigationTitle("Scan")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if canImport(RoomPlan) && !targetEnvironment(simulator)
struct RoomCaptureRepresentable: UIViewRepresentable {
    @Binding var finishRequested: Bool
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
        if !coordinator.stopped { view.captureSession.stop() }
    }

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
