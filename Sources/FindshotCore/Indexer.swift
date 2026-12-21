import Foundation
import GRDB
import Synchronization

public struct IndexOptions: Sendable {
    public enum Stages: String, Sendable, CaseIterable {
        case fast, describe, all
    }

    public var limit: Int?
    public var since: Date?
    public var stages: Stages
    public var concurrency: Int
    /// Leave files downloaded after reading them, instead of making them online-only again.
    public var keepDownloaded: Bool

    public init(limit: Int? = 50, since: Date? = nil, stages: Stages = .all, concurrency: Int = 4, keepDownloaded: Bool = false) {
        self.limit = limit
        self.since = since
        self.stages = stages
        self.concurrency = concurrency
        self.keepDownloaded = keepDownloaded
    }
}

public struct IndexProgress: Sendable {
    public enum Stage: String, Sendable {
        case scanning, text, describing, done
    }

    public var stage: Stage
    public var done: Int
    public var total: Int
    public var current: String?
    public var errors: Int
}

/// Runs the two stages over the newest screenshots that still need them: a fast stage
/// (download, OCR, feature print, thumbnail) and then descriptions. Each screenshot is
/// saved as it finishes, so a stopped run resumes where it left off.
public final class Indexer: Sendable {
    public let db: IndexDatabase
    public let folder: URL
    /// Files Dropbox wouldn't take back straight after they were read.
    private let stillDownloaded = Mutex<[URL]>([])

    public init(db: IndexDatabase, folder: URL = Paths.defaultFolder) {
        self.db = db
        self.folder = folder
    }

    public func scan() throws -> ScanResult {
        try Scanner(folder: folder).scan(into: db)
    }

    public func run(_ options: IndexOptions, progress: @escaping @Sendable (IndexProgress) -> Void) async throws {
        progress(IndexProgress(stage: .scanning, done: 0, total: 0, current: nil, errors: 0))
        defer { retryOnlineOnly() }
        _ = try scan()

        let selected = try await selection(options)

        if options.stages != .describe {
            let todo = selected.filter { $0.ocrVersion < StageVersion.fast }
            try await runFast(todo, options: options, progress: progress)
        }
        if options.stages != .fast {
            let ids = selected.compactMap(\.id)
            let todo = try await db.writer.read { db in
                try Screenshot.fetchAll(db, keys: ids)
                    .filter { $0.describeVersion < StageVersion.describe && $0.ocrVersion >= StageVersion.fast && $0.error == nil }
                    .sorted { $0.capturedAt > $1.capturedAt }
            }
            try await runDescribe(todo, options: options, progress: progress)
        }
        progress(IndexProgress(stage: .done, done: selected.count, total: selected.count, current: nil, errors: 0))
    }

    func makeOnlineOnly(_ url: URL) {
        if !ImageLoader.makeOnlineOnly(url) {
            stillDownloaded.withLock { $0.append(url) }
        }
    }

    /// Tries the files Dropbox refused again, a few times, once the run is over.
    func retryOnlineOnly() {
        for _ in 0..<3 {
            var urls = stillDownloaded.withLock { pending in
                defer { pending.removeAll() }
                return pending
            }
            guard !urls.isEmpty else { return }
            usleep(2_000_000)
            urls.removeAll { ImageLoader.makeOnlineOnly($0) }
            stillDownloaded.withLock { $0.append(contentsOf: urls) }
        }
    }

    func selection(_ options: IndexOptions) async throws -> [Screenshot] {
        try await db.writer.read { db in
            var request = Screenshot.all()
            switch options.stages {
            case .fast: request = request.filter(Screenshot.Columns.ocrVersion < StageVersion.fast)
            case .describe: request = request.filter(Screenshot.Columns.describeVersion < StageVersion.describe)
            case .all:
                request = request.filter(Screenshot.Columns.ocrVersion < StageVersion.fast || Screenshot.Columns.describeVersion < StageVersion.describe)
            }
            request = request.filter(sql: "error IS NULL")
            if let since = options.since {
                request = request.filter(Screenshot.Columns.capturedAt >= since)
            }
            request = request.order(Screenshot.Columns.capturedAt.desc)
            if let limit = options.limit { request = request.limit(limit) }
            return try request.fetchAll(db)
        }
    }

    func runFast(_ shots: [Screenshot], options: IndexOptions, progress: @escaping @Sendable (IndexProgress) -> Void) async throws {
        var done = 0, errors = 0
        progress(IndexProgress(stage: .text, done: 0, total: shots.count, current: nil, errors: 0))
        try await withThrowingTaskGroup(of: (String, Bool).self) { group in
            var iterator = shots.makeIterator()
            func addNext() {
                guard let shot = iterator.next() else { return }
                group.addTask { [self] in
                    let ok = try await processFast(shot, keepDownloaded: options.keepDownloaded)
                    return (shot.filename, ok)
                }
            }
            for _ in 0..<max(1, options.concurrency) { addNext() }
            while let (name, ok) = try await group.next() {
                try Task.checkCancellation()
                done += 1
                if !ok { errors += 1 }
                progress(IndexProgress(stage: .text, done: done, total: shots.count, current: name, errors: errors))
                addNext()
            }
        }
    }

    func processFast(_ original: Screenshot, keepDownloaded: Bool) async throws -> Bool {
        var shot = original
        do {
            let loaded = try await ImageLoader.load(shot.url)
            defer { if loaded.wasOnlineOnly && !keepDownloaded { makeOnlineOnly(shot.url) } }
            async let text = OCR.recognize(loaded.image)
            async let print = FeaturePrint.generate(loaded.image)
            shot.ocrText = try await text
            shot.featurePrint = try? await print
            shot.width = loaded.width
            shot.height = loaded.height
            shot.captureType = ImageLoader.captureType(shot.url)
            if let id = shot.id {
                try ImageLoader.writeThumbnail(loaded.image, to: Paths.thumbnailURL(for: id))
            }
            shot.indexedAt = Date()
            shot.error = nil
        } catch FindshotError.diskFull(let free) {
            throw FindshotError.diskFull(free)
        } catch where FindshotError.isModelLoadFailure(error) {
            throw FindshotError.visionUnavailable
        } catch {
            shot.error = error.localizedDescription
        }
        shot.ocrVersion = StageVersion.fast
        do {
            try await db.writer.write { [shot] db in try shot.update(db) }
        } catch {
            return false
        }
        return shot.error == nil
    }

    func runDescribe(_ shots: [Screenshot], options: IndexOptions, progress: @escaping @Sendable (IndexProgress) -> Void) async throws {
        guard !shots.isEmpty else { return }
        if let reason = Describer.availability() { throw FindshotError.modelUnavailable(reason) }
        let describer = try Describer()
        var errors = 0
        progress(IndexProgress(stage: .describing, done: 0, total: shots.count, current: nil, errors: 0))
        for (i, original) in shots.enumerated() {
            try Task.checkCancellation()
            var shot = original
            do {
                let loaded = try await ImageLoader.load(shot.url)
                defer { if loaded.wasOnlineOnly && !options.keepDownloaded { makeOnlineOnly(shot.url) } }
                let d = try await describer.describe(loaded.image, shot: shot)
                shot.summary = d.summary
                shot.kind = d.kind
                shot.tags = d.tags.joined(separator: ", ")
                if shot.titleSource != "filename" {
                    shot.appName = d.app ?? shot.appName
                    shot.windowTitle = d.windowTitle ?? shot.windowTitle
                    shot.titleSource = d.app == nil ? shot.titleSource : "model"
                }
                shot.describedAt = Date()
            } catch FindshotError.diskFull(let free) {
                throw FindshotError.diskFull(free)
            } catch {
                shot.error = "Describe: \(error.localizedDescription)"
                errors += 1
            }
            shot.describeVersion = StageVersion.describe
            try await db.writer.write { [shot] db in try shot.update(db) }
            progress(IndexProgress(stage: .describing, done: i + 1, total: shots.count, current: shot.filename, errors: errors))
        }
    }
}
