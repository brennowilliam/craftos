import Foundation
import CoreML
import Vision
import CraftCore

/// Finds outlets and switches in a camera frame with a Core ML object detector.
///
/// Drop a model named `OutletDetector.mlmodel` (Create ML object detection, labels "outlet" and
/// "switch") into the app target and this starts working. Until then `isAvailable` is false and
/// the app falls back to tapping outlets by hand. Detections are always shown as unconfirmed;
/// the user confirms each one.
final class OutletDetector {
    struct Detection {
        var kind: Obstruction.Kind
        var confidence: Float
        /// Vision normalized rect, origin bottom-left, in the un-rotated camera image.
        var boundingBox: CGRect
    }

    static let shared = OutletDetector()

    private let model: VNCoreMLModel?
    var isAvailable: Bool { model != nil }
    var minimumConfidence: Float = 0.4

    private init() {
        if let url = Bundle.main.url(forResource: "OutletDetector", withExtension: "mlmodelc"),
           let ml = try? MLModel(contentsOf: url) {
            model = try? VNCoreMLModel(for: ml)
        } else {
            model = nil
        }
    }

    func detect(in pixelBuffer: CVPixelBuffer, completion: @escaping ([Detection]) -> Void) {
        guard let model else { completion([]); return }
        let request = VNCoreMLRequest(model: model) { [minimumConfidence] request, _ in
            let results = (request.results as? [VNRecognizedObjectObservation]) ?? []
            let detections: [Detection] = results.compactMap { obs in
                guard let top = obs.labels.first, top.confidence >= minimumConfidence else { return nil }
                let kind: Obstruction.Kind = top.identifier.lowercased().contains("switch") ? .lightSwitch : .outlet
                return Detection(kind: kind, confidence: top.confidence, boundingBox: obs.boundingBox)
            }
            DispatchQueue.main.async { completion(detections) }
        }
        request.imageCropAndScaleOption = .scaleFill
        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
            do { try handler.perform([request]) } catch { DispatchQueue.main.async { completion([]) } }
        }
    }
}
