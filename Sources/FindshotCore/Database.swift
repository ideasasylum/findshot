import Foundation
import GRDB

public final class IndexDatabase: Sendable {
    public let writer: any DatabaseWriter

    public init(url: URL = Paths.databaseURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var config = Configuration()
        config.busyMode = .timeout(10)
        writer = try DatabasePool(path: url.path, configuration: config)
        try Self.migrator.migrate(writer)
    }

    public init(inMemory: Void) throws {
        writer = try DatabaseQueue()
        try Self.migrator.migrate(writer)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "screenshot") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("path", .text).notNull().unique()
                t.column("filename", .text).notNull()
                t.column("ext", .text).notNull()
                t.column("fileSize", .integer).notNull()
                t.column("mtime", .datetime).notNull()
                t.column("capturedAt", .datetime).notNull().indexed()
                t.column("width", .integer)
                t.column("height", .integer)
                t.column("scale", .integer).notNull().defaults(to: 1)
                t.column("captureType", .text)
                t.column("appName", .text).indexed()
                t.column("windowTitle", .text)
                t.column("titleSource", .text)
                t.column("ocrText", .text)
                t.column("summary", .text)
                t.column("tags", .text)
                t.column("kind", .text)
                t.column("featurePrint", .blob)
                t.column("ocrVersion", .integer).notNull().defaults(to: 0)
                t.column("describeVersion", .integer).notNull().defaults(to: 0)
                t.column("indexedAt", .datetime)
                t.column("describedAt", .datetime)
                t.column("error", .text)
            }
            try db.create(virtualTable: "screenshot_fts", using: FTS5()) { t in
                t.synchronize(withTable: "screenshot")
                t.tokenizer = .porter(wrapping: .unicode61())
                t.column("filename")
                t.column("appName")
                t.column("windowTitle")
                t.column("summary")
                t.column("tags")
                t.column("ocrText")
            }
        }
        migrator.registerMigration("v2: drop CleanShot as a model-guessed app") { db in
            try db.execute(sql: """
                UPDATE screenshot SET appName = NULL,
                    titleSource = CASE WHEN windowTitle IS NULL THEN NULL ELSE titleSource END
                WHERE titleSource = 'model' AND lower(appName) IN ('cleanshot', 'cleanshot x')
                """)
        }
        return migrator
    }
}
