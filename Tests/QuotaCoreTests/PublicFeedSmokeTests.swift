import XCTest
@testable import QuotaCore

final class PublicFeedSmokeTests: XCTestCase {
    func testLivePublicFeedsWhenExplicitlyEnabled() async throws {
        guard ProcessInfo.processInfo.environment["QUOTA_PUBLIC_FEED_SMOKE"] == "1" else {
            throw XCTSkip("Public-network integration check is opt-in; never calls account CLIs")
        }
        for provider in Provider.allCases {
            let events = try await PublicResetFeed.fetch(provider)
            XCTAssertFalse(events.isEmpty, "Public feed schema changed for \(provider.name)")
            XCTAssertTrue(events.allSatisfy { $0.source.scheme == "https" && $0.date <= Date() })
        }
    }
}
