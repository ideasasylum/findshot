import ArgumentParser
import FindshotCore
import Foundation

@main
struct Findshot: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Search your screenshots by their text, app, date and description.",
        subcommands: [IndexCommand.self, SearchCommand.self, ShowCommand.self, SimilarCommand.self, StatsCommand.self],
        defaultSubcommand: SearchCommand.self
    )
}

struct DatabaseOptions: ParsableArguments {
    @Option(help: "Screenshot folder.")
    var folder: String = Paths.defaultFolder.path

    var folderURL: URL { URL(fileURLWithPath: (folder as NSString).expandingTildeInPath) }

    func open() throws -> IndexDatabase { try IndexDatabase() }
}

enum Format {
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func number(_ n: Int) -> String {
        n.formatted(.number.grouping(.automatic))
    }

    static func abbreviate(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    static var isTTY: Bool { isatty(STDOUT_FILENO) == 1 }

    static func style(_ text: String, _ code: String) -> String {
        isTTY ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }

    static func highlight(_ snippet: String) -> String {
        snippet
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "«", with: isTTY ? "\u{1B}[30;43m" : "«")
            .replacingOccurrences(of: "»", with: isTTY ? "\u{1B}[0m" : "»")
    }
}

enum Terminal {
    /// Prints an inline image using iTerm2's image protocol.
    static func inlineImage(_ url: URL, widthCells: Int = 40) -> Bool {
        guard ProcessInfo.processInfo.environment["TERM_PROGRAM"] == "iTerm.app",
              let data = try? Data(contentsOf: url) else { return false }
        print("\u{1B}]1337;File=inline=1;width=\(widthCells);preserveAspectRatio=1:\(data.base64EncodedString())\u{07}")
        return true
    }

    static func quickLook(_ url: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        process.arguments = ["-p", url.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
    }
}
