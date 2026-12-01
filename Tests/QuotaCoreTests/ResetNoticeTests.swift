import XCTest
@testable import QuotaCore

final class ResetNoticeTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1900000000)
    func event(_ id: String, post: String? = nil, age: Double = 0, planned: Bool = false) -> PublicReset {
        var result = PublicReset(id: id, date: now.addingTimeInterval(age), kind: "重置卡发放", source: URL(string: "https://x.com/thsottiaux/status/\(post ?? id)")!, status: planned ? "预告" : "收录")
        result.planned = planned; return result
    }
    func temporaryStore() throws -> (URL, ActivityStore) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (directory, try ActivityStore(url: directory.appendingPathComponent("activity.sqlite")))
    }
    func testFirstLoadSilentThenNewEventAndPersistentAcknowledgement() async throws {
        let (directory, store) = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = event("old", age: -86400), new = event("new", age: 60)
        let initial = try await store.noticeCandidates([old], for: .codex, now: now)
        XCTAssertTrue(initial.isEmpty)
        let next = try await store.noticeCandidates([old, new], for: .codex, now: now.addingTimeInterval(180))
        XCTAssertEqual(next.map(\.id), ["new"])
        // Failed OS scheduling is not acknowledged, so it remains eligible for retry.
        let retry = try await store.noticeCandidates([old, new], for: .codex, now: now.addingTimeInterval(181))
        XCTAssertEqual(retry.map(\.id), ["new"])
        try await store.acknowledgeNotices(next, for: .codex)
        let reopened = try ActivityStore(url: directory.appendingPathComponent("activity.sqlite"))
        let afterRestart = try await reopened.noticeCandidates([new], for: .codex, now: now.addingTimeInterval(190))
        XCTAssertTrue(afterRestart.isEmpty)
    }
    func testPlanCompletionSourceAliasesAndIndependentProviders() async throws {
        let (directory, store) = try temporaryStore(); defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await store.noticeCandidates([], for: .codex, now: now)
        let plan = event("plan", post: "123", age: 60, planned: true)
        let completion = event("other-id", post: "123", age: 80)
        let candidates = try await store.noticeCandidates([plan, completion], for: .codex, now: now.addingTimeInterval(100))
        XCTAssertEqual(candidates.count, 1)
        try await store.acknowledgeNotices(candidates, for: .codex)
        let duplicate = try await store.noticeCandidates([completion], for: .codex, now: now.addingTimeInterval(120))
        XCTAssertTrue(duplicate.isEmpty)
        let otherProviderFirst = try await store.noticeCandidates([completion], for: .antigravity, now: now.addingTimeInterval(120))
        XCTAssertTrue(otherProviderFirst.isEmpty)
    }
    func testMutedAndReenabledNeverReplayOldEventsOrBackfilledArchive() async throws {
        let (directory, store) = try temporaryStore(); defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await store.noticeCandidates([], for: .codex, now: now)
        let recent = event("while-muted", age: 30)
        let muted = try await store.noticeCandidates([recent], for: .codex, now: now.addingTimeInterval(60), suppress: true)
        XCTAssertTrue(muted.isEmpty)
        let enabled = try await store.noticeCandidates([recent, event("backfilled", age: -86400)], for: .codex, now: now.addingTimeInterval(120))
        XCTAssertTrue(enabled.isEmpty)
        try await store.resetNoticeBaseline(.codex)
        let baseline = try await store.noticeCandidates([event("at-enable", age: 120)], for: .codex, now: now.addingTimeInterval(180))
        XCTAssertTrue(baseline.isEmpty)
    }
    func testExplicitScheduledResetDoesNotBecomeCompleteWhenDue() throws {
        let record: [String: Any] = ["id": "plan", "status": "scheduled", "reset_type": "banked", "announced_at": "2026-11-26T07:26:16Z", "scheduled_for": "2026-11-27T00:00:00Z", "text": "A banked reset is scheduled", "source": ["type": "x_post", "author": "thsottiaux", "url": "https://x.com/thsottiaux/status/123"]]
        let data = try JSONSerialization.data(withJSONObject: ["data": ["scheduled_reset": record, "active_watch": ["reset_chance_percent": 99]]])
        let parsed = try PublicResetFeed.parseScheduled(data, now: now)
        XCTAssertEqual(parsed.count, 1); XCTAssertTrue(parsed[0].planned)
        XCTAssertEqual(parsed[0].status, "预告"); XCTAssertEqual(parsed[0].author, "thsottiaux")
        XCTAssertEqual(parsed[0].quotation, "A banked reset is scheduled")
        let watchOnly = try JSONSerialization.data(withJSONObject: ["data": ["scheduled_reset": NSNull(), "active_watch": ["reset_chance_percent": 99]]])
        XCTAssertTrue(try PublicResetFeed.parseScheduled(watchOnly).isEmpty)
    }
    func testRSSPreservesOriginalPostAndAnnouncementText() throws {
        let xml = """
        <rss><channel><item><guid>p1</guid><link>https://geminireset.com/resets/p1/</link><pubDate>Thu, 26 Nov 2026 07:19:24 GMT</pubDate><category>Reset promised</category><description>Announcement summary.

        “Reset will follow.” — @_mohansolo https://x.com/_mohansolo/status/123</description></item></channel></rss>
        """
        let parsed = try PublicResetFeed.parse(Data(xml.utf8), provider: .antigravity, now: now)
        XCTAssertTrue(parsed[0].planned)
        XCTAssertEqual(parsed[0].quotation, "Reset will follow.")
        XCTAssertEqual(parsed[0].author, "@_mohansolo")
        XCTAssertEqual(parsed[0].source.absoluteString, "https://x.com/_mohansolo/status/123")
    }
    func testNativeGeminiGroupsPrecedeThirdPartyModels() throws {
        let snapshot = try QuotaParser.antigravity(["status": "SUCCESS", "command": ["name": "usage", "data": ["groups": ["Claude", "GPT", "Gemini Pro", "Gemini Flash"].map { ["name": $0, "buckets": [["window": "5h", "remaining_fraction": 0.5]]] }]]])
        let groups = QuotaGroupOrder.groups(snapshot.windows, provider: .antigravity)
        XCTAssertEqual(groups, ["Gemini Flash", "Gemini Pro", "Claude", "GPT"])
        XCTAssertFalse(QuotaGroupOrder.isNativeAntigravity("Claude"))
    }
}
