import CoreGraphics
import Foundation
import Vision

public enum OCR {
    public static func recognize(_ image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let observations = try await request.perform(on: image)
        return observations
            .sorted { a, b in
                let ay = a.boundingBox.origin.y, by = b.boundingBox.origin.y
                if abs(ay - by) > 0.01 { return ay > by }
                return a.boundingBox.origin.x < b.boundingBox.origin.x
            }
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}

public enum FeaturePrint {
    public static func generate(_ image: CGImage) async throws -> Data {
        let observation = try await GenerateImageFeaturePrintRequest().perform(on: image)
        return try JSONEncoder().encode(observation)
    }
}
