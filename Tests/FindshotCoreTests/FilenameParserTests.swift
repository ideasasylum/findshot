import Foundation
import Testing
@testable import FindshotCore

struct FilenameParserTests {
    let parser = FilenameParser(knownApps: [])
    let utc = TimeZone(identifier: "UTC")!

    func date(_ s: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = utc
        return f.date(from: s)!
    }

    @Test func plainCleanShot() {
        let p = parser.parse("CleanShot 2026-12-14 at 17.47.52@2x.png", timeZone: utc)
        #expect(p.capturedAt == date("2026-12-14 17:47:52"))
        #expect(p.scale == 2)
        #expect(p.appName == nil)
        #expect(p.windowTitle == nil)
    }

    @Test func cleanShotWithAppAndTitle() {
        let p = parser.parse("CleanShot 2022-10-20 at 15.08.03 Safari Sourdough Guide@2x.png", timeZone: utc)
        #expect(p.capturedAt == date("2022-10-20 15:08:03"))
        #expect(p.scale == 2)
        #expect(p.appName == "Safari")
        #expect(p.windowTitle == "Sourdough Guide")
    }

    @Test func multiWordApps() {
        #expect(parser.parse("CleanShot 2023-01-20 at 17.00.34 Spark Desktop Spark Desktop.png").appName == "Spark Desktop")
        #expect(parser.parse("CleanShot 2022-01-04 at 12.12.26 zoom.us Zoom Meeting.png").windowTitle == "Zoom Meeting")
        #expect(parser.parse("CleanShot 2021-05-01 at 10.00.00 Basecamp 3 Hey there.png").appName == "Basecamp 3")
        #expect(parser.parse("CleanShot 2023-06-16 at 11.19.16 iTerm2 ~code.png").appName == "iTerm")
        #expect(parser.parse("CleanShot 2023-06-16 at 11.19.16 Code Indexer.swift.png").appName == "Visual Studio Code")
    }

    @Test func unknownAppFallsBackToFirstWord() {
        let p = parser.parse("CleanShot 2023-11-07 at 17.40.05 Wobble Garden Plan › Notes.png")
        #expect(p.appName == "Wobble")
        #expect(p.windowTitle == "Garden Plan › Notes")
    }

    @Test func videos() {
        let p = parser.parse("CleanShot 2023-02-10 at 15.17.58 Safari Weather  Lisbon.mp4", timeZone: utc)
        #expect(p.capturedAt == date("2023-02-10 15:17:58"))
        #expect(p.appName == "Safari")
    }

    @Test func macOSScreenshotNames() {
        #expect(parser.parse("Screenshot 2019-02-06 at 15.08.12.png", timeZone: utc).capturedAt == date("2019-02-06 15:08:12"))
        #expect(parser.parse("Screen Shot 2018-03-22 at 16.51.41.png", timeZone: utc).capturedAt == date("2018-03-22 16:51:41"))
        #expect(parser.parse("Screenshot 2015-01-28 13.26.31.png", timeZone: utc).capturedAt == date("2015-01-28 13:26:31"))
        #expect(parser.parse("Screenshot 2024-03-01 at 1.05.09\u{202F}PM.png", timeZone: utc).capturedAt == date("2024-03-01 13:05:09"))
        #expect(parser.parse("Screenshot 2019-02-06 at 15.08.12.png").appName == nil)
    }

    @Test func appBeforeDate() {
        let p = parser.parse("Google Chrome 2020-05-12 at 18.27.35.png", timeZone: utc)
        #expect(p.appName == "Google Chrome")
        #expect(p.capturedAt == date("2020-05-12 18:27:35"))
    }

    @Test func unparseable() {
        let p = parser.parse("holiday-photo.png")
        #expect(p.capturedAt == nil)
        #expect(p.appName == nil)
    }
}
