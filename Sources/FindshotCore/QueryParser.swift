import Foundation

public struct SearchQuery: Equatable, Sendable {
    public var terms: [String] = []
    public var app: String?
    public var kind: String?
    public var ext: String?
    /// Inclusive lower bound on capture time.
    public var after: Date?
    /// Exclusive upper bound on capture time.
    public var before: Date?

    public init(terms: [String] = [], app: String? = nil, kind: String? = nil, ext: String? = nil, after: Date? = nil, before: Date? = nil) {
        self.terms = terms
        self.app = app
        self.kind = kind
        self.ext = ext
        self.after = after
        self.before = before
    }

    public var hasFilters: Bool { app != nil || kind != nil || ext != nil || after != nil || before != nil }
    public var isEmpty: Bool { terms.isEmpty && !hasFilters }
}

/// Free words plus `key:value` filters. Values with spaces can be quoted (`app:"Google Chrome"`)
/// or use underscores (`app:Google_Chrome`).
///
/// - `app:`, `kind:`, `ext:`
/// - `year:2024`
/// - `after:2024`, `after:2024-03`, `after:2024-03-15`: from the start of that period
/// - `before:…`: up to, not including, the start of that period
public enum QueryParser {
    public static func parse(_ text: String, timeZone: TimeZone = .current) -> SearchQuery {
        var query = SearchQuery()
        for token in tokenize(text) {
            guard let colon = token.firstIndex(of: ":"), colon != token.startIndex else {
                query.terms.append(token)
                continue
            }
            let key = token[..<colon].lowercased()
            let value = String(token[token.index(after: colon)...])
                .replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard !value.isEmpty else { continue }
            switch key {
            case "app": query.app = value
            case "kind": query.kind = value
            case "ext", "type": query.ext = value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            case "after", "since", "from":
                query.after = period(value, timeZone: timeZone)?.start
            case "before", "until":
                query.before = period(value, timeZone: timeZone)?.start
            case "year", "on", "in":
                if let p = period(value, timeZone: timeZone) {
                    query.after = p.start
                    query.before = p.end
                }
            default:
                query.terms.append(token)
            }
        }
        return query
    }

    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append(current) }
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens.map { token in
            token.contains(":") ? token : token.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }.filter { !$0.isEmpty }
    }

    /// The span covered by `2024`, `2024-03` or `2024-03-15`.
    static func period(_ value: String, timeZone: TimeZone) -> (start: Date, end: Date)? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard (1...3).contains(parts.count), parts[0] > 1900 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = DateComponents(year: parts[0], month: parts.count > 1 ? parts[1] : 1, day: parts.count > 2 ? parts[2] : 1)
        guard let start = calendar.date(from: comps) else { return nil }
        let unit: Calendar.Component = parts.count == 1 ? .year : parts.count == 2 ? .month : .day
        guard let end = calendar.date(byAdding: unit, value: 1, to: start) else { return nil }
        return (start, end)
    }
}
