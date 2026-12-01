import Foundation
import Darwin
import ProcessSupport

public final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    public init() {}
    public func cancel() { lock.lock(); value = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

// This object is confined to a single worker thread. No provider output is logged or persisted.
final class CLISession {
    private var pid: pid_t = 0
    private var input: Int32 = -1
    private var output: Int32 = -1
    private var errorOutput: Int32 = -1
    private var buffer = Data()
    private var errors = Data()
    private var total = 0
    private var eof = false
    private let deadline: TimeInterval
    private let cancellation: Cancellation
    private var reaped = false
    private var status: Int32 = 0
    private let limit: Int

    init(path: String, arguments: [String], cwd: String, timeout: TimeInterval, cancellation: Cancellation, limit: Int = 4 * 1024 * 1024) throws {
        self.deadline = ProcessInfo.processInfo.systemUptime + timeout
        self.cancellation = cancellation
        self.limit = limit
        guard !cancellation.cancelled else { throw QuotaError.cancelled }
        var stdinPipe: [Int32] = [0, 0], stdoutPipe: [Int32] = [0, 0], stderrPipe: [Int32] = [0, 0]
        guard pipe(&stdinPipe) == 0 else { throw QuotaError.launch }
        guard pipe(&stdoutPipe) == 0 else { stdinPipe.forEach { close($0) }; throw QuotaError.launch }
        guard pipe(&stderrPipe) == 0 else { (stdinPipe + stdoutPipe).forEach { close($0) }; throw QuotaError.launch }
        let all = stdinPipe + stdoutPipe + stderrPipe
        var env = ProcessInfo.processInfo.environment
        for key in ["GEMINI_API_KEY", "GOOGLE_API_KEY", "ANTHROPIC_API_KEY", "OPENAI_API_KEY", "OPENAI_ACCESS_TOKEN"] { env.removeValue(forKey: key) }
        env["PATH"] = [URL(fileURLWithPath: path).deletingLastPathComponent().path, "/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin"].joined(separator: ":")
        env["BROWSER"] = "/usr/bin/true"
        env["CI"] = "1"
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        let argv = ([path] + arguments).map { strdup($0) } + [nil]
        let envp = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        let result = qo_spawn(path, argv, envp, cwd, stdinPipe[0], stdoutPipe[1], stderrPipe[1], &pid)
        guard result == 0 else { all.forEach { close($0) }; pid = 0; throw QuotaError.launch }
        close(stdinPipe[0]); close(stdoutPipe[1]); close(stderrPipe[1])
        input = stdinPipe[1]; output = stdoutPipe[0]; errorOutput = stderrPipe[0]
        _ = fcntl(output, F_SETFL, O_NONBLOCK)
        _ = fcntl(errorOutput, F_SETFL, O_NONBLOCK)
        _ = fcntl(input, F_SETNOSIGPIPE, 1)
    }
    deinit { stop() }
    func stop() {
        if pid > 0 {
            kill(-pid, SIGKILL)
            if !reaped { while waitpid(pid, &status, 0) < 0 && errno == EINTR {} }
            pid = 0
        }
        for fd in [input, output, errorOutput] where fd >= 0 { close(fd) }
        input = -1; output = -1; errorOutput = -1
    }
    private func check() throws {
        if cancellation.cancelled { throw QuotaError.cancelled }
        if ProcessInfo.processInfo.systemUptime >= deadline { throw QuotaError.timeout }
    }
    private func pump() throws {
        try check()
        var bytes = [UInt8](repeating: 0, count: 8192)
        for fd in [output, errorOutput] {
            // Bound each pass so a continuously writing CLI cannot starve timeout/cancellation.
            for _ in 0..<32 {
                let count = read(fd, &bytes, bytes.count)
                if count > 0 {
                    if fd == output {
                        total += count
                        guard total <= limit else { throw QuotaError.outputLimit }
                        buffer.append(contentsOf: bytes.prefix(count))
                    } else {
                        guard errors.count + count <= 65536 else { throw QuotaError.outputLimit }
                        errors.append(contentsOf: bytes.prefix(count))
                    }
                } else {
                    if count == 0 && fd == output { eof = true }
                    if count < 0 && errno != EAGAIN && errno != EINTR { throw QuotaError.launch }
                    break
                }
            }
        }
        if !reaped { reaped = waitpid(pid, &status, WNOHANG) == pid }
        usleep(10000)
    }
    func send(_ object: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: .withoutEscapingSlashes) + Data([10])
        try data.withUnsafeBytes { pointer in
            var written = 0
            while written < data.count {
                try check()
                let n = write(input, pointer.baseAddress!.advanced(by: written), data.count - written)
                guard n > 0 else { throw QuotaError.launch }
                written += n
            }
        }
    }
    func rpc(_ id: Int, _ method: String, _ params: [String: Any]) throws -> [String: Any] {
        try send(["id": id, "method": method, "params": params])
        var lines = 0
        while lines < 512 {
            try check()
            if let end = buffer.firstIndex(of: 10) {
                let line = buffer.prefix(upTo: end)
                buffer.removeSubrange(...end)
                lines += 1
                guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any], (message["id"] as? Int) == id else { continue }
                if let error = message["error"] {
                    let text = String(data: (try? JSONSerialization.data(withJSONObject: error, options: .fragmentsAllowed)) ?? Data(), encoding: .utf8) ?? ""
                    throw QuotaError.classify(text)
                }
                guard let result = message["result"] as? [String: Any] else { throw QuotaError.malformed }
                return result
            }
            if eof { throw failure(.unsupported) }
            try pump()
        }
        throw QuotaError.outputLimit
    }
    func failure(_ fallback: QuotaError) -> QuotaError {
        QuotaError.classify(String(data: errors, encoding: .utf8) ?? "", fallback: fallback)
    }
    func usage() throws -> Snapshot {
        close(input); input = -1
        while true {
            try pump()
            // Some agy versions emit complete JSON but linger during shutdown. Parse only whole JSON.
            if let root = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
                do { return try QuotaParser.antigravity(root) }
                catch let error as QuotaError { throw error == .malformed ? failure(error) : error }
            }
            if eof && reaped { throw failure(buffer.isEmpty ? .network : .malformed) }
        }
    }
}

public struct CLIClient {
    public init() {}
    public func fetch(_ provider: Provider, path: String, timeout: TimeInterval = 40) async throws -> Snapshot {
        let cancellation = Cancellation()
        return try await withTaskCancellationHandler(operation: {
            try await Task.detached(priority: .utility) {
                let cwd = FileManager.default.temporaryDirectory.appendingPathComponent("quota-query-" + UUID().uuidString)
                try FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: cwd) }
                let arguments = provider == .codex ? ["app-server", "--stdio"] : ["--print", "/usage", "--output-format", "json", "--print-timeout", "\(max(1, Int(timeout - 2)))s", "--log-file", "/dev/null"]
                let session = try CLISession(path: path, arguments: arguments, cwd: cwd.path, timeout: timeout, cancellation: cancellation)
                defer { session.stop() }
                if provider == .antigravity { return try session.usage() }
                _ = try session.rpc(1, "initialize", ["clientInfo": ["name": "quota_observer", "version": "0.3.0"], "capabilities": ["experimentalApi": false]])
                try session.send(["method": "initialized", "params": [:]])
                let before = try session.rpc(2, "account/read", ["refreshToken": false])
                guard let account = before["account"] as? [String: Any], account["type"] as? String == "chatgpt" else { throw QuotaError.login }
                var snapshot = try QuotaParser.codex(session.rpc(3, "account/rateLimits/read", [:]))
                let after = try session.rpc(4, "account/read", ["refreshToken": false])
                guard let other = after["account"] as? [String: Any], NSDictionary(dictionary: account).isEqual(to: other) else { throw QuotaError.identityChanged }
                snapshot.plan = account["planType"] as? String
                return snapshot
            }.value
        }, onCancel: { cancellation.cancel() })
    }
}
