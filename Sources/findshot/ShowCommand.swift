import ArgumentParser
import FindshotCore
import Foundation

struct ShowCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "show", abstract: "Show everything stored for one screenshot.")

    @OptionGroup var db: DatabaseOptions

    @Argument(help: "Screenshot id, path or file name.")
    var target: String

    @Flag(help: "Show the thumbnail inline (iTerm2).")
    var preview = false

    static func find(_ target: String, in db: IndexDatabase) throws -> Screenshot? {
        if let id = Int64(target), let s = try db.screenshot(id: id) { return s }
        let expanded = (target as NSString).expandingTildeInPath
        if let s = try db.screenshot(path: expanded) { return s }
        return try db.screenshot(path: Paths.defaultFolder.appending(path: target).path)
    }

    mutating func run() async throws {
        let database = try db.open()
        guard let s = try Self.find(target, in: database) else {
            throw ValidationError("No screenshot matches \(target)")
        }
        if preview, let thumb = s.thumbnailURL { _ = Terminal.inlineImage(thumb, widthCells: 60) }
        let rows: [(String, String?)] = [
            ("id", s.id.map(String.init)),
            ("file", Format.abbreviate(s.path)),
            ("captured", Format.date.string(from: s.capturedAt)),
            ("size", s.width.map { w in "\(w)×\(s.height ?? 0)" + (s.scale > 1 ? " @\(s.scale)x" : "") }),
            ("capture", s.captureType),
            ("app", s.appName.map { $0 + (s.titleSource.map { " (from \($0))" } ?? "") }),
            ("window", s.windowTitle),
            ("kind", s.kind),
            ("tags", s.tags),
            ("summary", s.summary),
            ("indexed", s.indexedAt.map(Format.date.string(from:))),
            ("described", s.describedAt.map(Format.date.string(from:))),
            ("error", s.error),
        ]
        for (label, value) in rows {
            guard let value else { continue }
            print("\(Format.style(label.padding(toLength: 10, withPad: " ", startingAt: 0), "2"))\(value)")
        }
        if let text = s.ocrText, !text.isEmpty {
            print(Format.style("\ntext in image", "2"))
            print(text)
        }
    }
}

struct StatsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "stats", abstract: "Counts by stage, year, app and kind.")

    @OptionGroup var db: DatabaseOptions

    mutating func run() async throws {
        let s = try db.open().stats()
        print("Screenshots  \(Format.number(s.total))")
        print("Indexed      \(Format.number(s.indexed))")
        print("Described    \(Format.number(s.described))")
        print("Errors       \(Format.number(s.errors))")
        func line(_ label: String, _ facets: [Facet]) {
            guard !facets.isEmpty else { return }
            print("\n\(label)")
            for f in facets { print("  \(f.value.padding(toLength: 22, withPad: " ", startingAt: 0)) \(Format.number(f.count))") }
        }
        line("Years", s.years)
        line("Top apps", s.apps)
        line("Kinds", s.kinds)
    }
}
