import XCTest
@testable import QuotaCore

final class ActivityTests: XCTestCase {
    func snapshot(_ primary: Double, weekly: Double = 90, reset: Double = 2000000000) throws -> Snapshot {
        try QuotaParser.codex(["rateLimits": [
            "primary": ["usedPercent": 100 - primary, "resetsAt": reset, "windowDurationMins": 300],
            "secondary": ["usedPercent": 100 - weekly, "resetsAt": reset, "windowDurationMins": 10080]
        ]])
    }
    func testDailyIntensityPersistenceAndProviderIsolation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("activity.sqlite")
        let store = try ActivityStore(url: url)
        let start = Date(timeIntervalSince1970: 1796032800)
        try await store.record(snapshot(90), for: .codex, at: start)
        try await store.record(snapshot(80, weekly: 80), for: .codex, at: start.addingTimeInterval(180))
        // Primary and weekly both drop by 10: count one group's activity only once.
        let codex = try await store.days(for: .codex)
        XCTAssertEqual(codex.first?.score, 10)
        XCTAssertEqual(codex.first?.level, .active)
        let agy = try await store.days(for: .antigravity)
        XCTAssertTrue(agy.isEmpty)
        let reopened = try ActivityStore(url: url)
        let saved = try await reopened.days(for: .codex)
        XCTAssertEqual(saved.first?.score, 10)
        XCTAssertEqual(saved.first?.samples, 2)
    }
    func testResetLongGapMidnightAndManualRefreshDoNotInventActivity() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ActivityStore(url: directory.appendingPathComponent("activity.sqlite"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 23, minute: 57))!
        try await store.record(snapshot(90), for: .codex, at: start, calendar: calendar)
        try await store.record(snapshot(80), for: .codex, at: start.addingTimeInterval(1), calendar: calendar)
        try await store.record(snapshot(10), for: .codex, at: start.addingTimeInterval(180), calendar: calendar)
        try await store.record(snapshot(5, reset: 2000000300), for: .codex, at: start.addingTimeInterval(360), calendar: calendar)
        try await store.record(snapshot(1, reset: 2000000300), for: .codex, at: start.addingTimeInterval(3600), calendar: calendar)
        let days = try await store.days(for: .codex)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days.reduce(0) { $0 + $1.score }, 0)
        XCTAssertEqual(days.reduce(0) { $0 + $1.samples }, 4)
        try await store.resetBaseline(.codex)
        try await store.record(snapshot(0), for: .codex, at: start.addingTimeInterval(3780), calendar: calendar)
        let afterReconnect = try await store.days(for: .codex)
        XCTAssertEqual(afterReconnect.reduce(0) { $0 + $1.score }, 0)
    }
    func testQualitativeLevels() {
        XCTAssertEqual(ActivityLevel(score: 0).label, "未观测到活动")
        XCTAssertEqual(ActivityLevel(score: 0.1), .active)
        XCTAssertEqual(ActivityLevel(score: 20), .veryActive)
        XCTAssertEqual(ActivityLevel(score: 60), .intense)
    }
}
