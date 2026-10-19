import UIKit
import Vision
import EverythingFightsKit

/// Apple Vision on the photo: what's in it, plus a check for faces, people and text so we can
/// refuse those. All on the phone.
struct VisionScanner {
    struct Analysis {
        let labels: [ClassifierLabel]
        let peopleOrText: Bool
    }

    enum ScanError: Error { case noImage }

    func analyze(_ image: UIImage) async throws -> Analysis {
        // redraw first: fixes orientation and keeps the work small
        guard let cg = image.scaled(maxSide: 1024).cgImage else { throw ScanError.noImage }
        return try await Task.detached(priority: .userInitiated) {
            try Self.run(cg)
        }.value
    }

    static func run(_ cg: CGImage) throws -> Analysis {
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
        let classify = VNClassifyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        let humans = VNDetectHumanRectanglesRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .fast
        try handler.perform([classify, faces, humans, text])

        let labels = (classify.results ?? [])
            .filter { $0.confidence > 0.05 }
            .prefix(25)
            .map { ClassifierLabel($0.identifier, Double($0.confidence)) }
        let faceCount = (faces.results ?? []).filter { $0.confidence > 0.6 }.count
        let humanCount = (humans.results ?? []).filter { $0.confidence > 0.6 }.count
        let characters = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined().count
        return Analysis(labels: Array(labels), peopleOrText: faceCount > 0 || humanCount > 0 || characters >= 40)
    }

    /// Every label the classifier knows on this iOS version. Tests check the catalog against it.
    static func supportedIdentifiers() throws -> [String] {
        try VNClassifyImageRequest().supportedIdentifiers()
    }
}
