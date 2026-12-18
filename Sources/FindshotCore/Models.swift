import Foundation
import GRDB

public struct Screenshot: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Hashable, Sendable {
    public static let databaseTableName = "screenshot"

    public var id: Int64?
    public var path: String
    public var filename: String
    public var ext: String
    public var fileSize: Int64
    public var mtime: Date
    public var capturedAt: Date
    public var width: Int?
    public var height: Int?
    public var scale: Int
    public var captureType: String?
    public var appName: String?
    public var windowTitle: String?
    public var titleSource: String?
    public var ocrText: String?
    public var summary: String?
    public var tags: String?
    public var kind: String?
    public var featurePrint: Data?
    public var ocrVersion: Int
    public var describeVersion: Int
    public var indexedAt: Date?
    public var describedAt: Date?
    public var error: String?

    public var url: URL { URL(fileURLWithPath: path) }

    public var tagList: [String] {
        (tags ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public var isVideo: Bool { MediaKind.videoExtensions.contains(ext.lowercased()) }

    public var thumbnailURL: URL? {
        guard let id else { return nil }
        let url = Paths.thumbnailURL(for: id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    public enum Columns {
        static let path = Column(CodingKeys.path)
        static let capturedAt = Column(CodingKeys.capturedAt)
        static let appName = Column(CodingKeys.appName)
        static let kind = Column(CodingKeys.kind)
        static let ocrVersion = Column(CodingKeys.ocrVersion)
        static let describeVersion = Column(CodingKeys.describeVersion)
        static let indexedAt = Column(CodingKeys.indexedAt)
    }
}

public enum MediaKind {
    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "tiff", "webp"]
    public static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    public static var supportedExtensions: Set<String> { imageExtensions.union(videoExtensions) }
}

/// Bump these to re-run a stage over everything already indexed.
public enum StageVersion {
    public static let fast = 1
    public static let describe = 1
}
