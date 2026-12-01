import XCTest
import Darwin
@testable import QuotaCore

final class ProcessTests: XCTestCase {
    var directory: URL!
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("quota-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }
    func executable(_ body: String) throws -> String {
        let url = directory.appendingPathComponent(UUID().uuidString)
        try ("#!/bin/sh\n" + body).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url.path
    }
    func codexFixture(changed: Bool = false) throws -> String {
        try executable("""
        [ "$1" = "app-server" ] && [ "$2" = "--stdio" ] || exit 8
        IFS= read -r line
        case "$line" in *initialize*) ;; *) exit 9;; esac
        echo '{"method":"notice","params":{}}'
        echo '{"id":1,"result":{}}'
        IFS= read -r line
        case "$line" in *initialized*) ;; *) exit 10;; esac
        IFS= read -r line
        case "$line" in *account/read*) ;; *) exit 11;; esac
        echo '{"id":2,"result":{"account":{"type":"chatgpt","planType":"plus"}}}'
        IFS= read -r line
        case "$line" in *account/rateLimits/read*) ;; *) exit 12;; esac
        echo '{"id":3,"result":{"rateLimits":{"primary":{"usedPercent":35}}}}'
        IFS= read -r line
        echo '{"id":4,"result":{"account":{"type":"chatgpt","planType":"\(changed ? "pro" : "plus")"}}}'
        sleep 20
        """)
    }
    func testRPCHandshakeNotificationAndOfficialAccountChecks() async throws {
        let path = try codexFixture()
        let data = try await CLIClient().fetch(.codex, path: path, timeout: 2)
        XCTAssertEqual(data.windows.first?.remaining, 65)
        XCTAssertEqual(data.plan, "plus")
    }
    func testChangingAccountRejectsResult() async throws {
        let path = try codexFixture(changed: true)
        do { _ = try await CLIClient().fetch(.codex, path: path, timeout: 2); XCTFail() }
        catch { XCTAssertEqual(error as? QuotaError, .identityChanged) }
    }
    func testCompleteAgyJSONDoesNotWaitForLingeringExit() async throws {
        let path = try executable("""
        [ "$BROWSER" = '/usr/bin/true' ] && [ "$CI" = 1 ] || exit 9
        [ "$PWD" != '\(FileManager.default.currentDirectoryPath)' ] || exit 10
        if IFS= read -r anything; then exit 11; fi
        echo '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini","buckets":[{"window":"weekly","remaining_fraction":0.8}]}]}}}'
        sleep 20
        """)
        let start = Date()
        let value = try await CLIClient().fetch(.antigravity, path: path, timeout: 2)
        XCTAssertEqual(value.windows[0].remaining, 80)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }
    func testTimeoutAndDescendantCleanup() async throws {
        let marker = directory.appendingPathComponent("child-pid")
        let path = try executable("sleep 20 &\necho $! > '\(marker.path)'\nwait\n")
        do { _ = try await CLIClient().fetch(.antigravity, path: path, timeout: 1); XCTFail() }
        catch { XCTAssertEqual(error as? QuotaError, .timeout) }
        let pid = Int32(try String(contentsOf: marker).trimmingCharacters(in: .whitespacesAndNewlines))!
        for _ in 0..<40 {
            if kill(pid, 0) != 0 { return }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTFail("CLI descendant survived timeout")
    }
    func testCancellationIsPrompt() async throws {
        let path = try executable("sleep 20")
        let task = Task { try await CLIClient().fetch(.antigravity, path: path, timeout: 10) }
        try await Task.sleep(nanoseconds: 100_000_000)
        let started = Date(); task.cancel()
        do { _ = try await task.value; XCTFail() }
        catch { XCTAssertEqual(error as? QuotaError, .cancelled) }
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
    }
    func testOutputLimitAndNonJSON() async throws {
        let path = try executable("/usr/bin/yes x")
        do { _ = try await CLIClient().fetch(.antigravity, path: path, timeout: 3); XCTFail() }
        catch { XCTAssertEqual(error as? QuotaError, .outputLimit) }
        let bad = try executable("echo 'not json'")
        do { _ = try await CLIClient().fetch(.antigravity, path: bad, timeout: 1); XCTFail() }
        catch { XCTAssertEqual(error as? QuotaError, .malformed) }
    }
    func testServicesFailIndependently() async throws {
        let good = try codexFixture()
        let bad = try executable("echo '401 not logged in' >&2; exit 1")
        async let first = CLIClient().fetch(.codex, path: good, timeout: 2)
        async let second = CLIClient().fetch(.antigravity, path: bad, timeout: 2)
        let snapshot = try await first
        XCTAssertFalse(snapshot.windows.isEmpty)
        do { _ = try await second; XCTFail() } catch { XCTAssertEqual(error as? QuotaError, .login) }
    }
}
