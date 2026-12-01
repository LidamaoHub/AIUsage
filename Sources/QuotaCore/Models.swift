import Foundation
import CoreFoundation

public enum Provider: String, CaseIterable, Identifiable, Codable {
    case codex, antigravity
    public var id: String { rawValue }
    public var name: String { self == .codex ? "Codex" : "Antigravity" }
    public var executable: String { self == .codex ? "codex" : "agy" }
    public var installer: URL { URL(string: self == .codex ? "https://chatgpt.com/codex/install.sh" : "https://antigravity.google/cli/install.sh")! }
}

public enum QuotaError: String, Error, LocalizedError {
    case missing, launch, login, unsupported, network, rateLimited, timeout, outputLimit, malformed, empty, identityChanged, cancelled
    public var errorDescription: String? {
        switch self {
        case .missing: return "未找到官方 CLI。请安装或选择可执行文件。"
        case .launch: return "无法启动 CLI。请检查文件权限和路径。"
        case .login: return "需要官方账号登录。请重新连接后再验证。"
        case .unsupported: return "CLI 不支持所需命令。请通过官方入口更新版本。"
        case .network: return "未能连接服务。请检查网络后重试。"
        case .rateLimited: return "服务暂时限流。请稍后重试。"
        case .timeout: return "查询超时，已清理本次 CLI 进程。请检查网络或重新连接。"
        case .outputLimit: return "CLI 输出超出安全上限，已停止查询。"
        case .malformed: return "无法解析 CLI 回复。请确认版本支持结构化额度。"
        case .empty: return "服务没有返回可识别额度，未将缺失值视为零。"
        case .identityChanged: return "查询期间登录账号发生变化，请重新验证。"
        case .cancelled: return "操作已取消，可以重试。"
        }
    }
    public static func classify(_ text: String, fallback: QuotaError = .malformed) -> QuotaError {
        let value = text.lowercased()
        if ["429", "rate limit", "resource_exhausted", "too many requests"].contains(where: value.contains) { return .rateLimited }
        if ["401", "unauthenticated", "invalid_grant", "not logged in", "login required", "sign in", "authentication required"].contains(where: value.contains) { return .login }
        if ["unknown argument", "unknown option", "unrecognized option", "method not found", "-32601"].contains(where: value.contains) { return .unsupported }
        if ["network", "connection", "enotfound", "econn", "dns", "fetch failed"].contains(where: value.contains) { return .network }
        return fallback
    }
}

public struct QuotaWindow: Identifiable, Equatable {
    public let id: String
    public let group: String
    public let label: String
    public let remaining: Double
    public let reset: Date?
}
public struct QuotaWindowSlots {
    public let short: QuotaWindow?
    public let weekly: QuotaWindow?
    public init(_ windows: [QuotaWindow]) {
        let short = windows.first { $0.label == "5 小时" }
            ?? windows.first { $0.id.hasSuffix("/primary") && $0.label != "每周" }
            ?? windows.first { $0.label != "每周" && !$0.id.hasSuffix("/secondary") }
        self.short = short
        weekly = windows.first { $0.id != short?.id && ($0.label == "每周" || $0.id.hasSuffix("/secondary")) }
    }
}
public enum QuotaGroupOrder {
    public static func isNativeAntigravity(_ name: String) -> Bool { name.localizedCaseInsensitiveContains("gemini") }
    public static func groups(_ windows: [QuotaWindow], provider: Provider) -> [String] {
        let groups = Array(Set(windows.map(\.group))).sorted()
        guard provider == .antigravity else { return groups }
        return groups.filter(isNativeAntigravity) + groups.filter { !isNativeAntigravity($0) }
    }
}
public struct Credits: Equatable {
    public let group: String
    public let balance: String?
    public let unlimited: Bool?
    public let hasCredits: Bool?
}
public struct Snapshot: Equatable {
    public var windows: [QuotaWindow]
    public var credits: [Credits] = []
    public var resetCount: Int?
    public var resetCards: [ResetCard] = []
    public var plan: String?
    public var date = Date()
    public func nextCardExpiry(at now: Date = Date()) -> Date? {
        guard resetCount != 0 else { return nil }
        return resetCards.filter { $0.status == "available" }.compactMap(\.expiresAt).filter { $0 > now }.min()
    }
}

public struct ResetCard: Equatable {
    public let status: String
    public let expiresAt: Date?
}

// Pure transition model: a provider's action cannot alter the other provider.
public enum ConnectionPhase: Equatable {
    case missing, detected, installing, signingIn, verifying, ready, failed(QuotaError)
    public var busy: Bool { self == .installing || self == .signingIn || self == .verifying }
}
public struct ConnectionMachine {
    public private(set) var phase: ConnectionPhase = .missing
    public init() {}
    public mutating func detect(found: Bool) { if !phase.busy { phase = found ? .detected : .missing } }
    @discardableResult public mutating func begin(_ next: ConnectionPhase) -> Bool {
        guard !phase.busy, next == .installing || next == .signingIn || next == .verifying else { return false }
        phase = next; return true
    }
    public mutating func finish(_ error: QuotaError? = nil, verified: Bool = false) {
        phase = error.map(ConnectionPhase.failed) ?? (verified ? .ready : .detected)
    }
}

public enum QuotaParser {
    static func number(_ value: Any?) -> Double? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite else { return nil }
        return value.doubleValue
    }
    static func date(_ value: Any?) -> Date? {
        if let seconds = number(value), abs(seconds) < 253402300800 { return Date(timeIntervalSince1970: seconds) }
        guard let value = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value)
    }
    static func credits(_ value: Any?, group: String) -> Credits? {
        guard let item = value as? [String: Any] else { return nil }
        let balance = (item["balance"] as? String).flatMap { $0.count <= 80 ? $0 : nil }
            ?? number(item["balance"]).map { String($0) }
        func boolean(_ value: Any?) -> Bool? {
            guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        let unlimited = boolean(item["unlimited"])
        let has = boolean(item["hasCredits"])
        guard balance != nil || unlimited != nil || has != nil else { return nil }
        return Credits(group: group, balance: balance, unlimited: unlimited, hasCredits: has)
    }
    public static func codex(_ root: [String: Any]) throws -> Snapshot {
        var snapshot = Snapshot(windows: [])
        var buckets = root["rateLimitsByLimitId"] as? [String: Any] ?? [:]
        if buckets.isEmpty { buckets = ["codex": root["rateLimits"] ?? NSNull()] }
        for key in buckets.keys.sorted() {
            guard let bucket = buckets[key] as? [String: Any] else { continue }
            let name = bucket["limitName"] as? String ?? key
            for type in ["primary", "secondary"] {
                guard let window = bucket[type] as? [String: Any], let used = number(window["usedPercent"]), (0...100).contains(used) else { continue }
                let minutes = number(window["windowDurationMins"])
                let label: String
                switch minutes {
                case 300: label = "5 小时"
                case 10080: label = "每周"
                case let m? where m > 0: label = "\(m.formatted(.number.precision(.fractionLength(0...1)))) 分钟"
                default: label = type == "primary" ? "主额度窗口" : "次额度窗口"
                }
                snapshot.windows.append(QuotaWindow(id: "\(key)/\(type)", group: name, label: label, remaining: 100 - used, reset: date(window["resetsAt"])))
            }
            if let c = credits(bucket["credits"], group: name) { snapshot.credits.append(c) }
        }
        if let c = credits(root["credits"], group: "Codex"), !snapshot.credits.contains(c) { snapshot.credits.append(c) }
        if let resets = root["rateLimitResetCredits"] as? [String: Any], let count = number(resets["availableCount"]), count >= 0, count < Double(Int.max), count.rounded() == count { snapshot.resetCount = Int(count) }
        if let resets = root["rateLimitResetCredits"] as? [String: Any], let cards = resets["credits"] as? [[String: Any]] {
            snapshot.resetCards = cards.map { ResetCard(status: $0["status"] as? String ?? "unknown", expiresAt: date($0["expiresAt"])) }
        }
        guard !snapshot.windows.isEmpty || !snapshot.credits.isEmpty || snapshot.resetCount != nil else { throw QuotaError.empty }
        return snapshot
    }
    public static func antigravity(_ root: [String: Any]) throws -> Snapshot {
        guard root["status"] as? String == "SUCCESS" else {
            let data = (try? JSONSerialization.data(withJSONObject: root)) ?? Data()
            throw QuotaError.classify(String(data: data, encoding: .utf8) ?? "")
        }
        guard let command = root["command"] as? [String: Any], command["name"] as? String == "usage", let data = command["data"] as? [String: Any] else { throw QuotaError.unsupported }
        var snapshot = Snapshot(windows: [])
        for (i, group) in ((data["groups"] as? [[String: Any]]) ?? []).enumerated() {
            let name = group["name"] as? String ?? group["displayName"] as? String ?? "Antigravity"
            for (j, bucket) in ((group["buckets"] as? [[String: Any]]) ?? []).enumerated() {
                guard let fraction = number(bucket["remaining_fraction"] ?? bucket["remainingFraction"]), (0...1).contains(fraction) else { continue }
                let label = bucket["window"] as? String ?? bucket["name"] as? String ?? bucket["id"] as? String ?? "额度窗口"
                snapshot.windows.append(QuotaWindow(id: "\(i)/\(j)", group: name, label: label == "weekly" ? "每周" : label == "5h" ? "5 小时" : label, remaining: fraction * 100, reset: date(bucket["reset_time"] ?? bucket["resetTime"])))
            }
        }
        guard !snapshot.windows.isEmpty else { throw QuotaError.empty }
        return snapshot
    }
}

public enum CLIResolver {
    public static func resolve(_ provider: Provider, selected: String? = nil, environment: [String: String] = ProcessInfo.processInfo.environment, home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String? {
        if let selected, !selected.isEmpty { return selected.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: selected) ? selected : nil }
        let folders = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", home + "/.cargo/bin", home + "/.gemini/bin", home + "/.gemini/antigravity/bin", "/Applications/Codex.app/Contents/Resources"] + (environment["PATH"] ?? "").components(separatedBy: ":")
        return folders.filter { $0.hasPrefix("/") }.map { $0 + "/" + provider.executable }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
