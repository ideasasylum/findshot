import Foundation
import GRDB
import Vision

public struct SearchResult: Identifiable, Hashable, Sendable {
    public var screenshot: Screenshot
    /// Best-matching text with matches wrapped in « and ».
    public var snippet: String?
    public var id: Int64 { screenshot.id ?? 0 }

    public init(screenshot: Screenshot, snippet: String?) {
        self.screenshot = screenshot
        self.snippet = snippet
    }
}

public struct Facet: Identifiable, Hashable, Sendable {
    public var value: String
    public var count: Int
    public var id: String { value }
}

public struct IndexStats: Sendable {
    public var total: Int
    public var indexed: Int
    public var described: Int
    public var errors: Int
    public var years: [Facet]
    public var apps: [Facet]
    public var kinds: [Facet]

    public init(total: Int, indexed: Int, described: Int, errors: Int, years: [Facet], apps: [Facet], kinds: [Facet]) {
        self.total = total
        self.indexed = indexed
        self.described = described
        self.errors = errors
        self.years = years
        self.apps = apps
        self.kinds = kinds
    }
}

public enum ResultSort: String, CaseIterable, Sendable {
    case relevance, newest, oldest
}

extension IndexDatabase {
    /// Searches the index. Plain browsing lists only indexed screenshots unless `includeUnindexed`
    /// is set. Free words and filters also match unindexed ones by their file name, so the
    /// sidebar's counts match what a filter shows.
    public func search(_ query: SearchQuery, sort: ResultSort = .relevance, limit: Int = 500, includeUnindexed: Bool = false) throws -> [SearchResult] {
        var (conditions, arguments) = Self.filters(for: query)
        let pattern = Self.pattern(for: query)

        let sql: String
        if pattern != nil {
            let order = switch sort {
            case .relevance: "bm25(screenshot_fts, 1.0, 6.0, 8.0, 4.0, 4.0, 2.0)"
            case .newest: "s.capturedAt DESC"
            case .oldest: "s.capturedAt ASC"
            }
            sql = """
                SELECT s.*, snippet(screenshot_fts, -1, '«', '»', '…', 14) AS snip
                FROM screenshot s JOIN screenshot_fts ON screenshot_fts.rowid = s.id
                WHERE \(conditions.joined(separator: " AND "))
                ORDER BY \(order) LIMIT ?
                """
        } else {
            if !includeUnindexed && !query.hasFilters { conditions.append("s.indexedAt IS NOT NULL") }
            let whereClause = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
            let order = sort == .oldest ? "ASC" : "DESC"
            sql = "SELECT s.*, NULL AS snip FROM screenshot s \(whereClause) ORDER BY s.capturedAt \(order) LIMIT ?"
        }
        arguments.append(limit)

        return try writer.read { db in
            try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments)).map { row in
                let shot = try Screenshot(row: row)
                return SearchResult(screenshot: shot, snippet: Self.usefulSnippet(row["snip"], for: shot))
            }
        }
    }

    public enum FacetGroup: Sendable {
        case year, app, kind
    }

    /// SQL conditions for a query: full-text match first, then its filters, leaving out the
    /// filter for `excluding` so a facet group counts what each of its values would show.
    static func filters(for query: SearchQuery, excluding: FacetGroup? = nil) -> ([String], [any DatabaseValueConvertible]) {
        var conditions: [String] = []
        var arguments: [any DatabaseValueConvertible] = []
        if let pattern = pattern(for: query) {
            conditions.append("screenshot_fts MATCH ?")
            arguments.append(pattern)
        }
        if let app = query.app, excluding != .app {
            conditions.append("s.appName = ? COLLATE NOCASE")
            arguments.append(app)
        }
        if let kind = query.kind, excluding != .kind {
            conditions.append("s.kind = ? COLLATE NOCASE")
            arguments.append(kind)
        }
        if let ext = query.ext {
            conditions.append("s.ext = ? COLLATE NOCASE")
            arguments.append(ext)
        }
        if let after = query.after, excluding != .year {
            conditions.append("s.capturedAt >= ?")
            arguments.append(after)
        }
        if let before = query.before, excluding != .year {
            conditions.append("s.capturedAt < ?")
            arguments.append(before)
        }
        return (conditions, arguments)
    }

    static func pattern(for query: SearchQuery) -> FTS5Pattern? {
        query.terms.isEmpty ? nil : FTS5Pattern(matchingAllPrefixesIn: query.terms.joined(separator: " "))
    }

    /// Counts by year, app and kind of the screenshots a query finds. Each group ignores its
    /// own filter, so picking an app still shows the other apps' counts.
    public func facets(for query: SearchQuery, topApps: Int = 12) throws -> (years: [Facet], apps: [Facet], kinds: [Facet]) {
        func groupSQL(_ group: FacetGroup) -> (String, [any DatabaseValueConvertible]) {
            var (conditions, arguments) = Self.filters(for: query, excluding: group)
            let (value, extra, tail) = switch group {
            case .year: ("strftime('%Y', s.capturedAt, 'localtime')", nil as String?, "GROUP BY v ORDER BY v DESC")
            case .app: ("s.appName", "s.appName IS NOT NULL", "GROUP BY v COLLATE NOCASE ORDER BY c DESC LIMIT \(topApps)")
            case .kind: ("s.kind", "s.kind IS NOT NULL", "GROUP BY v ORDER BY c DESC")
            }
            if let extra { conditions.append(extra) }
            let join = Self.pattern(for: query) == nil ? "" : "JOIN screenshot_fts ON screenshot_fts.rowid = s.id"
            let whereClause = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
            return ("SELECT \(value) AS v, COUNT(*) AS c FROM screenshot s \(join) \(whereClause) \(tail)", arguments)
        }
        return try writer.read { db in
            func fetch(_ group: FacetGroup) throws -> [Facet] {
                let (sql, arguments) = groupSQL(group)
                return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments)).map { Facet(value: $0[0], count: $0[1]) }
            }
            return (try fetch(.year), try fetch(.app), try fetch(.kind))
        }
    }

    /// Drops snippets that only repeat the file name, which the result already shows.
    static func usefulSnippet(_ snippet: String?, for shot: Screenshot) -> String? {
        guard let snippet else { return nil }
        let plain = snippet.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "…"))
        return shot.filename.contains(plain) ? nil : snippet
    }

    public func screenshot(id: Int64) throws -> Screenshot? {
        try writer.read { try Screenshot.fetchOne($0, key: id) }
    }

    public func screenshot(path: String) throws -> Screenshot? {
        try writer.read { try Screenshot.filter(Screenshot.Columns.path == path).fetchOne($0) }
    }

    /// Indexed screenshots ordered by how visually close they are to `id`.
    public func similar(to id: Int64, limit: Int = 100) throws -> [SearchResult] {
        let rows = try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT id, featurePrint FROM screenshot WHERE featurePrint IS NOT NULL")
        }
        let decoder = JSONDecoder()
        var prints: [Int64: FeaturePrintObservation] = [:]
        for row in rows {
            let data: Data = row["featurePrint"]
            if let fp = try? decoder.decode(FeaturePrintObservation.self, from: data) {
                prints[row["id"]] = fp
            }
        }
        guard let base = prints[id] else { return [] }
        let ranked = prints
            .filter { $0.key != id }
            .compactMap { key, fp in (try? base.distance(to: fp)).map { (key, $0) } }
            .sorted { $0.1 < $1.1 }
            .prefix(limit)
        let ids = ranked.map(\.0)
        let byId = try writer.read { db in
            Dictionary(uniqueKeysWithValues: try Screenshot.fetchAll(db, keys: ids).map { ($0.id!, $0) })
        }
        return ids.compactMap { byId[$0].map { SearchResult(screenshot: $0, snippet: nil) } }
    }

    public func stats(topApps: Int = 12) throws -> IndexStats {
        try writer.read { db in
            let total = try Screenshot.fetchCount(db)
            let indexed = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM screenshot WHERE indexedAt IS NOT NULL") ?? 0
            let described = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM screenshot WHERE describedAt IS NOT NULL") ?? 0
            let errors = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM screenshot WHERE error IS NOT NULL") ?? 0
            func facets(_ sql: String) throws -> [Facet] {
                try Row.fetchAll(db, sql: sql).map { Facet(value: $0[0], count: $0[1]) }
            }
            return IndexStats(
                total: total, indexed: indexed, described: described, errors: errors,
                years: try facets("SELECT strftime('%Y', capturedAt, 'localtime') AS y, COUNT(*) FROM screenshot GROUP BY y ORDER BY y DESC"),
                apps: try facets("SELECT appName, COUNT(*) AS c FROM screenshot WHERE appName IS NOT NULL GROUP BY appName COLLATE NOCASE ORDER BY c DESC LIMIT \(topApps)"),
                kinds: try facets("SELECT kind, COUNT(*) AS c FROM screenshot WHERE kind IS NOT NULL GROUP BY kind ORDER BY c DESC")
            )
        }
    }

    public func appNames(prefix: String, limit: Int = 8) throws -> [Facet] {
        try writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT appName, COUNT(*) AS c FROM screenshot WHERE appName LIKE ? GROUP BY appName COLLATE NOCASE ORDER BY c DESC LIMIT ?",
                arguments: [prefix + "%", limit]
            ).map { Facet(value: $0[0], count: $0[1]) }
        }
    }
}
