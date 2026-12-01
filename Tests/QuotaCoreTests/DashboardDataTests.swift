import XCTest
@testable import QuotaCore

final class DashboardDataTests: XCTestCase {
    func testWeeklyOnlyQuotaNeverAppearsAsBothShortAndWeekly() throws {
        let data = try QuotaParser.codex(["rateLimits": ["primary": ["usedPercent": 20, "windowDurationMins": 10080]]])
        let slots = QuotaWindowSlots(data.windows)
        XCTAssertNil(slots.short)
        XCTAssertEqual(slots.weekly?.remaining, 80)
        let agy = try QuotaParser.antigravity(["status": "SUCCESS", "command": ["name": "usage", "data": ["groups": [["name": "Gemini", "buckets": [["window": "weekly", "remaining_fraction": 0.7]]]]]]])
        XCTAssertNil(QuotaWindowSlots(agy.windows).short)
        XCTAssertEqual(QuotaWindowSlots(agy.windows).weekly?.label, "每周")
    }
    func testEarliestAvailableRewardCardIsNotAQuotaResetTime() throws {
        let now = Date(timeIntervalSince1970: 1900000000)
        let root: [String: Any] = ["rateLimits": ["primary": ["usedPercent": 10, "resetsAt": 1900000010]], "rateLimitResetCredits": [
            "availableCount": 3,
            "credits": [
                ["status": "available", "expiresAt": 1900000900],
                ["status": "consumed", "expiresAt": 1900000100],
                ["status": "available", "expiresAt": 1899999900],
                ["status": "available", "expiresAt": 1900000300],
                ["status": "available", "expiresAt": NSNull()]
            ]
        ]]
        let result = try QuotaParser.codex(root)
        XCTAssertEqual(result.nextCardExpiry(at: now), Date(timeIntervalSince1970: 1900000300))
        XCTAssertNotEqual(result.nextCardExpiry(at: now), result.windows.first?.reset)
    }
    func testRewardCountIsAuthoritativeAndUnknownExpiryStaysAbsent() throws {
        let zero = try QuotaParser.codex(["rateLimitResetCredits": ["availableCount": 0, "credits": [["status": "available", "expiresAt": 2000000000]]]])
        XCTAssertNil(zero.nextCardExpiry())
        let unknown = try QuotaParser.codex(["rateLimitResetCredits": ["availableCount": 2, "credits": NSNull()]])
        XCTAssertNil(unknown.nextCardExpiry())
    }
    func testCodexPublicRecordsExcludeFutureSignalsAndUnsafeLinks() throws {
        func event(_ id: String, type: String = "banked_reset", status: String = "recorded", date: String = "2026-11-26T07:26:16.000Z", source: String = "https://x.com/example/status/1") -> [String: Any] {
            ["id": id, "type": type, "status": status, "announced_at": NSNull(), "effective_at": date, "source_url": source]
        }
        let rows = [event("valid"), event("signal", status: "planned"), event("future", date: "2099-11-26T07:26:16Z"), event("script", source: "javascript:alert(1)"), event("other", type: "limit_change")]
        let data = try JSONSerialization.data(withJSONObject: ["events": rows])
        let result = try PublicResetFeed.parse(data, provider: .codex, now: Date(timeIntervalSince1970: 1900000000))
        XCTAssertEqual(result.map(\.id), ["valid"])
        XCTAssertEqual(result.first?.status, "收录")
        XCTAssertEqual(result.first?.kind, "重置卡发放")
    }
    func testRSSShowsConfirmedAndExplicitPromisesWithoutLimitChanges() throws {
        let xml = """
        <rss><channel>
        <item><guid>confirmed</guid><link>https://geminireset.com/resets/2026-11-26/</link><pubDate>Thu, 26 Nov 2026 07:19:24 GMT</pubDate><category>Confirmed reset</category></item>
        <item><guid>promise</guid><link>https://geminireset.com/resets/promise/</link><pubDate>Thu, 26 Nov 2026 07:19:24 GMT</pubDate><category>Reset promised</category></item>
        <item><guid>limit</guid><link>https://geminireset.com/resets/limit/</link><pubDate>Thu, 26 Nov 2026 07:19:24 GMT</pubDate><category>Limit change</category></item>
        </channel></rss>
        """
        let result = try PublicResetFeed.parse(Data(xml.utf8), provider: .antigravity, now: Date(timeIntervalSince1970: 1900000000))
        XCTAssertEqual(Set(result.map(\.id)), Set(["confirmed", "promise"]))
        XCTAssertTrue(result.first { $0.id == "promise" }!.planned)
        XCTAssertThrowsError(try PublicResetFeed.parse(Data("not XML".utf8), provider: .antigravity))
    }
    func testCalendarIsMondayFirstAndFutureCellsAreNotHistoricalUsage() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12))!
        let days = ActivityGrid.days(ending: monday, calendar: calendar)
        XCTAssertEqual(days.count, 182)
        XCTAssertEqual(calendar.component(.weekday, from: days[0].date), 2)
        XCTAssertEqual(days.filter(\.future).count, 6)
        XCTAssertEqual(days.last { !$0.future }?.key, "2026-11-30")
        XCTAssertEqual(Set(days.map(\.key)).count, days.count)
        let sunday = calendar.date(byAdding: .day, value: 6, to: monday)!
        XCTAssertEqual(ActivityGrid.days(ending: sunday, calendar: calendar).filter(\.future).count, 0)
    }
}
