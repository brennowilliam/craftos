import Foundation
import simd

/// Small text log in the app's Documents folder, kept across launches up to a size limit, so a failed scan or
/// placement can be read back from a connected phone. Holds no images.
enum DebugLog {
    private static let queue = DispatchQueue(label: "com.craftos.debuglog")
    private static let start = Date()
    private static let handle: FileHandle? = {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = dir.appendingPathComponent("ar-log.txt")
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size == 0 || size > 200_000 { FileManager.default.createFile(atPath: url.path, contents: nil) }
        let handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        try? handle?.write(contentsOf: Data("== launch \(Date())\n".utf8))
        return handle
    }()

    static func write(_ line: String) {
        let t = String(format: "%7.1f ", Date().timeIntervalSince(start))
        queue.async { try? handle?.write(contentsOf: Data((t + line + "\n").utf8)) }
    }

    static func text(_ v: SIMD3<Float>) -> String { String(format: "(%.2f, %.2f, %.2f)", v.x, v.y, v.z) }
}

#if !targetEnvironment(simulator)
import ARKit

/// Owns the one ARSession that the room scan and the AR preview share. Because tracking never
/// stops between them, walls from the scan are already in the preview's world coordinates.
final class ARHub: NSObject, ARSessionDelegate {
    static let shared = ARHub()

    private(set) var session = ARSession()
    var onAnchors: (() -> Void)?
    var onFrame: ((ARFrame) -> Void)?
    private var lastFrameTime: TimeInterval = 0

    /// Starts over with a new session, for a new scan or a preview without one.
    func makeFreshSession() -> ARSession {
        session.pause()
        session = ARSession()
        return session
    }

    /// RoomPlan uses the session's delegate while scanning, so take it over afterwards.
    func takeOver() { session.delegate = self }

    func pause() { session.pause() }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { onAnchors?() }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { onAnchors?() }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard let onFrame, frame.timestamp - lastFrameTime > 0.5 else { return }
        lastFrameTime = frame.timestamp
        onFrame(frame)
    }

    /// Find the same room again after the app was in the background, so the scan still lines up.
    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }
    func sessionWasInterrupted(_ session: ARSession) { DebugLog.write("session interrupted") }
    func sessionInterruptionEnded(_ session: ARSession) { DebugLog.write("session interruption ended") }
    func session(_ session: ARSession, didFailWithError error: Error) { DebugLog.write("session failed: \(error)") }
}
#endif
