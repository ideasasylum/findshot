import Foundation
import Testing
@testable import FindshotCore

struct QueryParserTests {
    let utc = TimeZone(identifier: "UTC")!

    func day(_ s: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = utc
        return f.date(from: s)!
    }

    @Test func wordsAndFilters() {
        let q = QueryParser.parse("stripe webhook app:Safari kind:code ext:.MP4", timeZone: utc)
        #expect(q.terms == ["stripe", "webhook"])
        #expect(q.app == "Safari")
        #expect(q.kind == "code")
        #expect(q.ext == "mp4")
    }

    @Test func valuesWithSpaces() {
        #expect(QueryParser.parse("app:\"Google Chrome\" error").app == "Google Chrome")
        #expect(QueryParser.parse("app:Google_Chrome").app == "Google Chrome")
        #expect(QueryParser.parse("kind:video_call").kind == "video call")
    }

    @Test func dates() {
        let year = QueryParser.parse("year:2024", timeZone: utc)
        #expect(year.after == day("2024-01-01"))
        #expect(year.before == day("2025-01-01"))

        let range = QueryParser.parse("after:2024-03 before:2024-06-30", timeZone: utc)
        #expect(range.after == day("2024-03-01"))
        #expect(range.before == day("2024-06-30"))
    }

    @Test func unknownKeysAndBadDatesStayAsWords() {
        let q = QueryParser.parse("http://example.com after:soon", timeZone: utc)
        #expect(q.terms == ["http://example.com"])
        #expect(q.after == nil)
    }
}
