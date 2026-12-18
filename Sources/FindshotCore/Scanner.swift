import Foundation
import GRDB

public struct ScanResult: Sendable {
    public var files: Int
    public var added: Int
    public var changed: Int
    public var removed: Int
}

/// Lists the screenshot folder and keeps one row per file. Reads only file attributes,
/// so online-only Dropbox files are not downloaded.
public struct Scanner: Sendable {
    public let folder: URL
    public let parser: FilenameParser

    public init(folder: URL, parser: FilenameParser = FilenameParser()) {
        self.folder = folder
        self.parser = parser
    }

    public func scan(into db: IndexDatabase) throws -> ScanResult {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .creationDateKey, .isRegularFileKey]
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
            .filter { MediaKind.supportedExtensions.contains($0.pathExtension.lowercased()) }

        return try db.writer.write { db in
            var existing: [String: (id: Int64, size: Int64, mtime: Date)] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, path, fileSize, mtime FROM screenshot") {
                existing[row["path"]] = (row["id"], row["fileSize"], row["mtime"])
            }

            var result = ScanResult(files: urls.count, added: 0, changed: 0, removed: 0)
            var seen = Set<String>()

            for url in urls {
                let values = try url.resourceValues(forKeys: Set(keys))
                guard values.isRegularFile == true else { continue }
                let path = url.path
                seen.insert(path)
                let size = Int64(values.fileSize ?? 0)
                let mtime = values.contentModificationDate ?? Date.distantPast

                if let old = existing[path] {
                    if old.size == size && abs(old.mtime.timeIntervalSince(mtime)) < 1 { continue }
                    try db.execute(
                        sql: "UPDATE screenshot SET fileSize = ?, mtime = ?, ocrVersion = 0, describeVersion = 0, error = NULL WHERE id = ?",
                        arguments: [size, mtime, old.id]
                    )
                    result.changed += 1
                    continue
                }

                let filename = url.lastPathComponent
                let parsed = parser.parse(filename)
                var shot = Screenshot(
                    id: nil, path: path, filename: filename, ext: url.pathExtension.lowercased(),
                    fileSize: size, mtime: mtime,
                    capturedAt: parsed.capturedAt ?? values.creationDate ?? mtime,
                    width: nil, height: nil, scale: parsed.scale, captureType: nil,
                    appName: parsed.appName, windowTitle: parsed.windowTitle,
                    titleSource: parsed.appName == nil ? nil : "filename",
                    ocrText: nil, summary: nil, tags: nil, kind: nil, featurePrint: nil,
                    ocrVersion: 0, describeVersion: 0, indexedAt: nil, describedAt: nil, error: nil
                )
                try shot.insert(db)
                result.added += 1
            }

            for (path, old) in existing where !seen.contains(path) {
                try db.execute(sql: "DELETE FROM screenshot WHERE id = ?", arguments: [old.id])
                try? FileManager.default.removeItem(at: Paths.thumbnailURL(for: old.id))
                result.removed += 1
            }
            return result
        }
    }
}
