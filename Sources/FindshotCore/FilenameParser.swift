import Foundation

public struct ParsedFilename: Equatable, Sendable {
    public var capturedAt: Date?
    public var scale: Int
    public var appName: String?
    public var windowTitle: String?
}

/// Parses names like:
/// - `CleanShot 2022-10-20 at 15.08.03 Safari Sourdough Guide@2x.png`
/// - `Screenshot 2019-02-06 at 15.08.12.png`, `Screenshot 2015-01-28 13.26.31.png`
/// - `Screen Shot 2018-03-22 at 16.51.41.png`, with an optional AM/PM
/// - `Google Chrome 2020-05-12 at 18.27.35.png` (an app name before the date)
public struct FilenameParser: Sendable {
    public static let builtInApps: [String] = [
        "Google Chrome", "Spark Desktop", "Basecamp 3", "Visual Studio Code", "Microsoft Teams",
        "Microsoft Outlook", "Microsoft Excel", "Microsoft Word", "Arc", "Safari", "Slack", "iTerm2", "iTerm",
        "zoom.us", "Spark", "Linear", "Figma", "Fantastical", "Finder", "Mail", "Messages", "Notes",
        "Preview", "Terminal", "Xcode", "Cursor", "Ghostty", "Firefox", "TablePlus", "Postico 2", "Postico",
        "1Password", "Things", "Obsidian", "Notion", "Discord", "CleanShot X", "CleanShot",
    ]

    /// Process names CleanShot records that differ from the app's usual name.
    public static let aliases = ["Code": "Visual Studio Code", "iTerm2": "iTerm"]

    private let apps: [String]

    public init(knownApps: [String] = FilenameParser.installedApps()) {
        let all = Set(knownApps + Self.builtInApps).filter { !$0.isEmpty }
        apps = all.sorted { $0.count > $1.count }
    }

    public static func installedApps() -> [String] {
        let fm = FileManager.default
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                    fm.homeDirectoryForCurrentUser.appending(path: "Applications").path]
        return dirs.flatMap { dir in
            ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
                .filter { $0.hasSuffix(".app") }
                .map { String($0.dropLast(4)) }
        }
    }

    nonisolated(unsafe) private static let pattern = /^(?<prefix>.*?)\s*(?<date>\d{4}-\d{2}-\d{2})(?:\s+at)?\s+(?<h>\d{1,2})\.(?<m>\d{2})\.(?<s>\d{2})(?:[\s\u{202F}]?(?<ampm>[AaPp][Mm]))?(?<rest>.*)$/

    public func parse(_ filename: String, timeZone: TimeZone = .current) -> ParsedFilename {
        var stem = (filename as NSString).deletingPathExtension
        var scale = 1
        if stem.hasSuffix("@2x") {
            scale = 2
            stem.removeLast(3)
        } else if stem.hasSuffix("@3x") {
            scale = 3
            stem.removeLast(3)
        }

        guard let match = stem.wholeMatch(of: Self.pattern) else {
            return ParsedFilename(capturedAt: nil, scale: scale, appName: nil, windowTitle: nil)
        }

        let date = Self.date(
            day: String(match.date), hour: Int(match.h) ?? 0, minute: Int(match.m) ?? 0,
            second: Int(match.s) ?? 0, ampm: match.ampm.map(String.init), timeZone: timeZone
        )

        var appName: String?
        var title: String?
        let prefix = match.prefix.trimmingCharacters(in: .whitespaces)
        let rest = match.rest.trimmingCharacters(in: .whitespaces)

        if !rest.isEmpty {
            (appName, title) = splitAppAndTitle(rest)
        } else if !prefix.isEmpty, !["CleanShot", "Screenshot", "Screen Shot"].contains(prefix) {
            appName = prefix
        }

        return ParsedFilename(capturedAt: date, scale: scale, appName: appName.map { Self.aliases[$0] ?? $0 }, windowTitle: title)
    }

    func splitAppAndTitle(_ text: String) -> (String?, String?) {
        let lower = text.lowercased()
        for app in apps {
            let a = app.lowercased()
            if lower == a { return (app, nil) }
            if lower.hasPrefix(a + " ") {
                let title = String(text.dropFirst(app.count)).trimmingCharacters(in: .whitespaces)
                return (app, title.isEmpty ? nil : title)
            }
        }
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        return (parts.first, parts.count > 1 ? parts[1] : nil)
    }

    static func date(day: String, hour: Int, minute: Int, second: Int, ampm: String?, timeZone: TimeZone) -> Date? {
        let d = day.split(separator: "-").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        var h = hour
        if let ampm = ampm?.uppercased() {
            if ampm == "PM", h < 12 { h += 12 }
            if ampm == "AM", h == 12 { h = 0 }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: h, minute: minute, second: second))
    }
}
