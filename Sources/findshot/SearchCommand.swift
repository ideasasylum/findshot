import ArgumentParser
import FindshotCore
import Foundation

struct SearchCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "search",
        abstract: "Search indexed screenshots.",
        discussion: """
            Free words match the text in the image, the description, tags, app, window title and file name.
            Filters: app:Safari  kind:code  ext:mp4  year:2024  after:2024-03  before:2024-06-30
            Quote values with spaces (app:"Google Chrome") or use underscores (app:Google_Chrome).
            """
    )

    @OptionGroup var db: DatabaseOptions

    @Argument(help: "Words and filters.")
    var query: [String] = []

    @Option(name: .shortAndLong, help: "How many results to show.")
    var limit: Int = 20

    @Option(help: "relevance, newest or oldest.")
    var sort: ResultSort = .relevance

    @Flag(help: "Print results as JSON.")
    var json = false

    @Flag(help: "Show thumbnails inline (iTerm2).")
    var preview = false

    @Option(help: "Open result number N in Quick Look.")
    var open: Int?

    mutating func run() async throws {
        let database = try db.open()
        let parsed = QueryParser.parse(query.joined(separator: " "))
        let results = try database.search(parsed, sort: parsed.terms.isEmpty && sort == .relevance ? .newest : sort, limit: limit)
        let stats = try database.stats()

        if json {
            try printJSON(results)
            return
        }

        if results.isEmpty {
            print("No screenshots match. \(Format.number(stats.indexed)) of \(Format.number(stats.total)) are indexed.")
            return
        }

        for (i, r) in results.enumerated() {
            let s = r.screenshot
            let n = Format.style(String(format: "%2d", i + 1), "33")
            let app = Format.style(s.appName ?? "–", "36")
            let title = s.windowTitle ?? s.summary.map { String($0.prefix(70)) } ?? s.filename
            print("\(n)  \(Format.date.string(from: s.capturedAt))  \(app)  \(Format.style(title, "1"))")
            if let snippet = r.snippet, !snippet.isEmpty {
                print("    \(Format.highlight(snippet))")
            } else if let summary = s.summary, s.windowTitle != nil {
                print("    \(summary.prefix(140))")
            }
            print("    \(Format.style(Format.abbreviate(s.path), "2"))")
            if preview, let thumb = s.thumbnailURL {
                _ = Terminal.inlineImage(thumb)
            }
        }
        print(Format.style("\(results.count) shown · \(Format.number(stats.indexed)) of \(Format.number(stats.total)) indexed", "2"))

        if let open {
            guard results.indices.contains(open - 1) else { throw ValidationError("--open must be between 1 and \(results.count)") }
            try Terminal.quickLook(results[open - 1].screenshot.url)
        }
    }

    func printJSON(_ results: [SearchResult]) throws {
        let iso = ISO8601DateFormatter()
        let items: [[String: Any]] = results.map { r in
            let s = r.screenshot
            var d: [String: Any] = [
                "id": s.id ?? 0, "path": s.path, "capturedAt": iso.string(from: s.capturedAt), "tags": s.tagList,
            ]
            d["app"] = s.appName
            d["windowTitle"] = s.windowTitle
            d["summary"] = s.summary
            d["kind"] = s.kind
            d["snippet"] = r.snippet
            d["thumbnail"] = s.thumbnailURL?.path
            return d
        }
        let data = try JSONSerialization.data(withJSONObject: items, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        print(String(decoding: data, as: UTF8.self))
    }
}

extension ResultSort: ExpressibleByArgument {}

struct SimilarCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "similar", abstract: "List screenshots that look like the given one.")

    @OptionGroup var db: DatabaseOptions

    @Argument(help: "Screenshot id or path.")
    var target: String

    @Option(name: .shortAndLong) var limit: Int = 10

    mutating func run() async throws {
        let database = try db.open()
        guard let shot = try ShowCommand.find(target, in: database), let id = shot.id else {
            throw ValidationError("No indexed screenshot matches \(target)")
        }
        let results = try database.similar(to: id, limit: limit)
        for (i, r) in results.enumerated() {
            let s = r.screenshot
            print("\(String(format: "%2d", i + 1))  \(Format.date.string(from: s.capturedAt))  \(s.appName ?? "–")  \(Format.abbreviate(s.path))")
        }
    }
}
