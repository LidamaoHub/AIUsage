import XCTest
@testable import QuotaCore

final class ParserTests: XCTestCase {
    func testCodexMultipleBucketsAndCreditsAreSeparate() throws {
        let parsed = try QuotaParser.codex([
            "rateLimitsByLimitId": ["codex": ["primary": ["usedPercent": 25, "windowDurationMins": 300, "resetsAt": 1900000000], "credits": ["balance": "12.5", "unlimited": false]],
                                    "other": ["secondary": ["usedPercent": 100, "windowDurationMins": 10080]]],
            "rateLimitResetCredits": ["availableCount": 2]
        ])
        XCTAssertEqual(parsed.windows.map(\.remaining), [75, 0])
        XCTAssertEqual(parsed.windows.map(\.label), ["5 小时", "每周"])
        XCTAssertEqual(parsed.credits.first?.balance, "12.5")
        XCTAssertEqual(parsed.resetCount, 2)
        XCTAssertNil(parsed.windows.last?.reset)
    }
    func testMissingOrInvalidQuotaIsNeverZero() {
        for value: Any in [true, -1, 101, Double.nan, "20"] {
            XCTAssertThrowsError(try QuotaParser.codex(["rateLimits": ["primary": ["usedPercent": value]]]))
        }
        XCTAssertThrowsError(try QuotaParser.codex([:]))
        XCTAssertThrowsError(try QuotaParser.antigravity(["status": "SUCCESS", "command": ["name": "usage", "data": ["groups": []]]]))
    }
    func testAgyPreservesReturnedWindowsOnly() throws {
        let parsed = try QuotaParser.antigravity(["status": "SUCCESS", "command": ["name": "usage", "data": ["groups": [["name": "Gemini", "buckets": [["window": "weekly", "remaining_fraction": 0.64, "reset_time": "2026-12-01T10:00:00.123Z"], ["remaining_fraction": 2], ["remaining_fraction": true]]]]]]])
        XCTAssertEqual(parsed.windows.count, 1)
        XCTAssertEqual(parsed.windows[0].remaining, 64)
        XCTAssertNotNil(parsed.windows[0].reset)
        XCTAssertTrue(parsed.credits.isEmpty)
    }
    func testFailureClassificationDoesNotExposeRawMessage() {
        XCTAssertEqual(QuotaError.classify("secret@example.com invalid_grant"), .login)
        XCTAssertEqual(QuotaError.classify("429 bearer sensitive"), .rateLimited)
        XCTAssertEqual(QuotaError.classify("unknown option --print"), .unsupported)
        XCTAssertFalse(QuotaError.login.localizedDescription.contains("secret"))
    }
    func testOnboardingCancellationRetryAndIndependentServices() {
        var codex = ConnectionMachine(), agy = ConnectionMachine()
        codex.detect(found: true)
        XCTAssertTrue(codex.begin(.verifying))
        XCTAssertFalse(codex.begin(.installing))
        agy.detect(found: false)
        XCTAssertTrue(agy.begin(.installing))
        agy.finish(.cancelled)
        XCTAssertEqual(codex.phase, .verifying)
        XCTAssertTrue(agy.begin(.installing))
        agy.finish(); agy.detect(found: true)
        XCTAssertTrue(agy.begin(.signingIn))
        agy.finish(); XCTAssertTrue(agy.begin(.verifying))
        agy.finish(.login); XCTAssertTrue(agy.begin(.verifying))
        agy.finish(verified: true); codex.finish(.network)
        XCTAssertEqual(agy.phase, .ready)
    }
    func testExplicitMissingPathDoesNotFallBackToOtherAccountCLI() {
        XCTAssertNil(CLIResolver.resolve(.codex, selected: "/not-present/codex"))
    }
}
