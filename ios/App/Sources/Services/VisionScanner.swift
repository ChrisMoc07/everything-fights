import UIKit
import Vision
import EverythingFightsKit

/// Runs Apple's on-device Vision models on a photo: object labels, plus face/person/text checks
/// so photos of people or documents are refused. Nothing leaves the phone.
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

    /// Every label the classifier on this OS version can produce (used by tests to check the catalog).
    static func supportedIdentifiers() throws -> [String] {
        try VNClassifyImageRequest().supportedIdentifiers()
    }
}
