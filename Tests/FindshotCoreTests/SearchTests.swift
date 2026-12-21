import Foundation
import GRDB
import Testing
@testable import FindshotCore

struct SearchTests {
    func makeDB() throws -> IndexDatabase {
        let db = try IndexDatabase(inMemory: ())
        try db.writer.write { db in
            func insert(_ name: String, app: String?, title: String? = nil, ocr: String? = nil, summary: String? = nil, kind: String? = nil, daysAgo: Double, indexed: Bool = true) throws {
                var s = Screenshot(
                    id: nil, path: "/shots/\(name)", filename: name, ext: "png", fileSize: 1, mtime: .now,
                    capturedAt: Date(timeIntervalSinceNow: -daysAgo * 86_400), width: nil, height: nil, scale: 1,
                    captureType: nil, appName: app, windowTitle: title, titleSource: nil, ocrText: ocr, summary: summary,
                    tags: nil, kind: kind, featurePrint: nil, ocrVersion: 1, describeVersion: 1,
                    indexedAt: indexed ? .now : nil, describedAt: nil, error: nil
                )
                try s.insert(db)
            }
            try insert("a.png", app: "Safari", title: "Stripe webhooks", ocr: "Webhook endpoints failed", kind: "web page", daysAgo: 10)
            try insert("b.png", app: "Slack", ocr: "the stripe webhook is failing again", summary: "A chat about payments", kind: "chat", daysAgo: 1)
            try insert("c.png", app: "iTerm", ocr: "bin/rails test", kind: "terminal", daysAgo: 400)
            try insert("d.png", app: nil, daysAgo: 2, indexed: false)
        }
        return db
    }

    @Test func facetsCountWhatTheSearchFinds() throws {
        let db = try makeDB()
        let words = try db.facets(for: QueryParser.parse("stripe"))
        #expect(Set(words.apps.map(\.value)) == ["Safari", "Slack"])
        #expect(words.kinds.map(\.count).reduce(0, +) == 2)

        let picked = try db.facets(for: QueryParser.parse("stripe app:Slack"))
        #expect(Set(picked.apps.map(\.value)) == ["Safari", "Slack"])
        #expect(picked.kinds.map(\.value) == ["chat"])
    }

    @Test func titleMatchesRankAboveBodyText() throws {
        let results = try makeDB().search(QueryParser.parse("stripe webhook"))
        #expect(results.map(\.screenshot.filename) == ["a.png", "b.png"])
        #expect(results[1].snippet?.contains("«webhook»") == true)
    }

    @Test func prefixMatching() throws {
        #expect(try makeDB().search(QueryParser.parse("webho")).count == 2)
    }

    @Test func filters() throws {
        let db = try makeDB()
        #expect(try db.search(QueryParser.parse("stripe app:slack")).map(\.screenshot.filename) == ["b.png"])
        #expect(try db.search(QueryParser.parse("kind:terminal")).map(\.screenshot.filename) == ["c.png"])
        let recent = SearchQuery(after: Date(timeIntervalSinceNow: -30 * 86_400))
        #expect(try db.search(recent).map(\.screenshot.filename) == ["b.png", "d.png", "a.png"])
        let old = SearchQuery(before: Date(timeIntervalSinceNow: -30 * 86_400))
        #expect(try db.search(old).map(\.screenshot.filename) == ["c.png"])
    }

    @Test func browsingListsIndexedNewestFirst() throws {
        let db = try makeDB()
        #expect(try db.search(SearchQuery()).map(\.screenshot.filename) == ["b.png", "a.png", "c.png"])
        #expect(try db.search(SearchQuery(), includeUnindexed: true).first?.screenshot.filename == "b.png")
        #expect(try db.search(SearchQuery(), includeUnindexed: true).count == 4)
    }

    @Test func stats() throws {
        let s = try makeDB().stats()
        #expect(s.total == 4)
        #expect(s.indexed == 3)
        #expect(s.apps.first?.count == 1)
    }
}
