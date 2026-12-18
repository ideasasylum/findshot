import ArgumentParser
import FindshotCore
import Foundation

struct IndexCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "index",
        abstract: "Index the newest screenshots that aren't indexed yet.",
        discussion: "Reading an online-only Dropbox screenshot downloads it; it is made online-only again once read. Safe to stop with Ctrl-C and run again."
    )

    @OptionGroup var db: DatabaseOptions

    @Option(name: .shortAndLong, help: "How many screenshots to process, newest first.")
    var limit: Int = 50

    @Flag(help: "Process every screenshot that still needs it (ignores --limit).")
    var all = false

    @Option(help: "Only screenshots captured on or after this date (YYYY-MM-DD).")
    var since: String?

    @Option(help: "Which stage to run: fast (text, thumbnails), describe, or all.")
    var stage: IndexOptions.Stages = .all

    @Flag(help: "Leave online-only files downloaded after reading them.")
    var keepDownloaded = false

    @Flag(help: "Only list the folder and update the index of files. Downloads nothing.")
    var scanOnly = false

    mutating func run() async throws {
        let database = try db.open()
        let indexer = Indexer(db: database, folder: db.folderURL)

        if scanOnly {
            let r = try indexer.scan()
            print("\(Format.number(r.files)) files · \(r.added) new · \(r.changed) changed · \(r.removed) removed")
            return
        }

        var sinceDate: Date?
        if let since {
            guard let d = QueryParser.parse("after:\(since)").after else {
                throw ValidationError("--since must look like 2024, 2024-03 or 2024-03-15")
            }
            sinceDate = d
        }

        let options = IndexOptions(limit: all ? nil : limit, since: sinceDate, stages: stage, keepDownloaded: keepDownloaded)
        let started = Date()
        let printer = ProgressPrinter()
        try await indexer.run(options) { printer.update($0) }
        printer.finish()

        let stats = try database.stats()
        let secs = Int(Date().timeIntervalSince(started))
        print("Done in \(secs)s. \(Format.number(stats.indexed)) of \(Format.number(stats.total)) indexed, \(Format.number(stats.described)) described, \(stats.errors) errors.")
    }
}

extension IndexOptions.Stages: ExpressibleByArgument {}

final class ProgressPrinter: @unchecked Sendable {
    private let lock = NSLock()
    private var lastStage: IndexProgress.Stage?
    private var stageStart = Date()

    func update(_ p: IndexProgress) {
        lock.lock()
        defer { lock.unlock() }
        if p.stage != lastStage {
            if lastStage == .text || lastStage == .describing { FileHandle.standardError.write("\n") }
            lastStage = p.stage
            stageStart = Date()
            if p.stage == .scanning { FileHandle.standardError.write("Scanning folder…\n") }
        }
        guard p.stage == .text || p.stage == .describing else { return }
        let label = p.stage == .text ? "Text    " : "Describe"
        let width = 24
        let filled = p.total == 0 ? width : Int(Double(p.done) / Double(p.total) * Double(width))
        let bar = String(repeating: "━", count: filled) + String(repeating: "─", count: width - filled)
        let elapsed = Date().timeIntervalSince(stageStart)
        let each = p.done > 0 ? String(format: "%.1fs each", elapsed / Double(p.done)) : ""
        let errs = p.errors > 0 ? " · \(p.errors) errors" : ""
        FileHandle.standardError.write("\r\u{1B}[K\(label)  \(bar)  \(p.done)/\(p.total)  \(each)\(errs)")
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        if lastStage == .text || lastStage == .describing { FileHandle.standardError.write("\n") }
    }
}

extension FileHandle {
    func write(_ string: String) {
        write(Data(string.utf8))
    }
}
