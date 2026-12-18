import Foundation

public enum Paths {
    public static var defaultFolder: URL {
        if let override = ProcessInfo.processInfo.environment["FINDSHOT_FOLDER"] {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/CloudStorage/Dropbox/Screenshots")
    }

    public static var supportDirectory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Findshot")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static var databaseURL: URL {
        if let override = ProcessInfo.processInfo.environment["FINDSHOT_DB"] {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        return supportDirectory.appending(path: "index.sqlite")
    }

    public static var thumbnailDirectory: URL {
        let base: URL
        if let override = ProcessInfo.processInfo.environment["FINDSHOT_DB"] {
            base = URL(fileURLWithPath: (override as NSString).expandingTildeInPath).deletingLastPathComponent()
        } else {
            base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "Findshot")
        }
        let url = base.appending(path: "thumbs")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static func thumbnailURL(for id: Int64) -> URL {
        thumbnailDirectory.appending(path: "\(id).jpg")
    }
}
