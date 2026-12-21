import AppKit
import FindshotCore
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            similarTo = nil
            scheduleSearch()
        }
    }
    var sort: ResultSort = .relevance {
        didSet { if sort != oldValue { runSearch() } }
    }
    private(set) var results: [SearchResult] = []
    var selectedID: Int64?
    private(set) var stats = IndexStats(total: 0, indexed: 0, described: 0, errors: 0, years: [], apps: [], kinds: [])
    /// Sidebar counts for what the current search finds.
    private(set) var facets: (years: [Facet], apps: [Facet], kinds: [Facet]) = ([], [], [])
    private(set) var similarTo: Screenshot?
    private(set) var progress: IndexProgress?
    private(set) var isIndexing = false
    var errorMessage: String?
    var quickLookURL: URL?

    let db: IndexDatabase?
    private let indexer: Indexer?
    private var searchTask: Task<Void, Never>?
    private var indexTask: Task<Void, Never>?
    private var watcher: FolderWatcher?
    /// New screenshots arrived while a run was going; run again when it finishes.
    private var catchUpAgain = false
    /// Stopped by hand or by an error: don't index new screenshots until asked again.
    private var autoIndexPaused = false

    init() {
        do {
            let db = try IndexDatabase()
            self.db = db
            indexer = Indexer(db: db)
        } catch {
            db = nil
            indexer = nil
            errorMessage = "Couldn't open the index: \(error.localizedDescription)"
        }
        refreshStats()
        // `open Findshot.app --args -query "app:Safari invoice"` starts with that search.
        query = UserDefaults.standard.string(forKey: "query") ?? ""
        runSearch()
        if stats.total == 0 { scanFolder() }
        startWatching()
    }

    var selected: Screenshot? {
        results.first { $0.id == selectedID }?.screenshot ?? results.first?.screenshot
    }

    var parsedQuery: SearchQuery { QueryParser.parse(query) }

    var highlightTerms: [String] {
        parsedQuery.terms.map { $0.lowercased() }.filter { $0.count > 1 }
    }

    // MARK: Search

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            runSearch()
        }
    }

    func runSearch() {
        guard let db else { return }
        if similarTo != nil { return }
        do {
            let q = parsedQuery
            let effectiveSort: ResultSort = q.terms.isEmpty && sort == .relevance ? .newest : sort
            results = try db.search(q, sort: effectiveSort, limit: 1000)
            facets = try db.facets(for: q, topApps: 10)
            if let id = selectedID, !results.contains(where: { $0.id == id }) {
                selectedID = results.first?.id
            } else if selectedID == nil {
                selectedID = results.first?.id
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshStats() {
        guard let db else { return }
        stats = (try? db.stats(topApps: 10)) ?? stats
    }

    func suggestions() -> [Facet] {
        guard let db, let last = query.split(separator: " ", omittingEmptySubsequences: false).last,
              last.lowercased().hasPrefix("app:") else { return [] }
        let prefix = String(last.dropFirst(4)).replacingOccurrences(of: "_", with: " ")
        return ((try? db.appNames(prefix: prefix)) ?? []).filter { $0.value.lowercased() != prefix.lowercased() }
    }

    func completion(for app: String) -> String {
        var parts = query.split(separator: " ").map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        parts.append("app:" + app.replacingOccurrences(of: " ", with: "_"))
        return parts.joined(separator: " ") + " "
    }

    // MARK: Sidebar tokens

    func isActive(_ key: String, _ value: String) -> Bool {
        tokenValue(key)?.lowercased() == value.lowercased()
    }

    func toggle(_ key: String, _ value: String) {
        let active = isActive(key, value)
        var parts = QueryTokens.split(query).filter { !$0.lowercased().hasPrefix(key + ":") }
        if !active { parts.append(key + ":" + value.replacingOccurrences(of: " ", with: "_")) }
        query = parts.joined(separator: " ")
    }

    func showRecent() {
        let week = Calendar.current.date(byAdding: .day, value: -7, to: .now)!
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        var parts = QueryTokens.split(query).filter { !$0.lowercased().hasPrefix("after:") && !$0.lowercased().hasPrefix("year:") }
        parts.append("after:" + f.string(from: week))
        query = parts.joined(separator: " ")
    }

    private func tokenValue(_ key: String) -> String? {
        QueryTokens.split(query)
            .first { $0.lowercased().hasPrefix(key + ":") }
            .map { String($0.dropFirst(key.count + 1)).replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    }

    // MARK: Similar

    func showSimilar(_ shot: Screenshot) {
        guard let db, let id = shot.id else { return }
        Task {
            let found = await Task.detached { (try? db.similar(to: id, limit: 200)) ?? [] }.value
            similarTo = shot
            results = [SearchResult(screenshot: shot, snippet: nil)] + found
            selectedID = id
        }
    }

    func clearSimilar() {
        similarTo = nil
        runSearch()
    }

    // MARK: Indexing

    func scanFolder() {
        guard let indexer else { return }
        Task {
            do {
                _ = try await Task.detached { try indexer.scan() }.value
                refreshStats()
                runSearch()
            } catch {
                errorMessage = "Couldn't read the screenshot folder: \(error.localizedDescription)"
            }
        }
    }

    /// Keeps the index up to date while the app is open: catches up on anything added since
    /// the last run, then indexes new screenshots as they land. Waits for the first run to
    /// be started from the welcome screen.
    private func startWatching() {
        guard let indexer else { return }
        watcher = FolderWatcher(folder: indexer.folder) { [weak self] in self?.catchUp() }
        catchUp()
    }

    private func catchUp() {
        guard stats.indexed > 0, !autoIndexPaused else { return }
        if isIndexing {
            catchUpAgain = true
        } else {
            startIndexing(limit: nil, automatic: true)
        }
    }

    func startIndexing(limit: Int?, automatic: Bool = false) {
        guard let indexer, !isIndexing else { return }
        if !automatic { autoIndexPaused = false }
        catchUpAgain = false
        isIndexing = true
        progress = nil
        indexTask = Task { [weak self] in
            do {
                try await indexer.run(IndexOptions(limit: limit)) { p in
                    Task { @MainActor in self?.handle(p) }
                }
            } catch is CancellationError {
            } catch {
                self?.autoIndexPaused = true
                self?.errorMessage = error.localizedDescription
            }
            guard let self else { return }
            isIndexing = false
            refreshStats()
            runSearch()
            if catchUpAgain { catchUp() }
        }
    }

    func stopIndexing() {
        autoIndexPaused = true
        catchUpAgain = false
        indexTask?.cancel()
    }

    private func handle(_ p: IndexProgress) {
        progress = p
        if p.done > 0 {
            refreshStats()
            runSearch()
        }
    }

    // MARK: Actions

    func open(_ shot: Screenshot) { NSWorkspace.shared.open(shot.url) }

    func reveal(_ shot: Screenshot) { NSWorkspace.shared.activateFileViewerSelecting([shot.url]) }

    func copyImage(_ shot: Screenshot) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let image = NSImage(contentsOf: shot.url) {
            pb.writeObjects([image])
        } else {
            pb.writeObjects([shot.url as NSURL])
        }
    }

    func copyText(_ shot: Screenshot) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(shot.ocrText ?? "", forType: .string)
    }
}

enum QueryTokens {
    /// Splits on spaces outside quotes, keeping quotes in the tokens.
    static func split(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" { inQuotes.toggle() }
            if ch == " " && !inQuotes {
                if !current.isEmpty { tokens.append(current) }
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}
