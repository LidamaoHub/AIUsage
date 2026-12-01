import Foundation
import CSQLite

public enum ActivityLevel: Int {
    case quiet, active, veryActive, intense
    public var label: String {
        switch self {
        case .quiet: return "未观测到活动"
        case .active: return "活跃"
        case .veryActive: return "很活跃"
        case .intense: return "高强度使用"
        }
    }
    public init(score: Double) {
        self = score <= 0 ? .quiet : score < 20 ? .active : score < 60 ? .veryActive : .intense
    }
}

public struct ActivityDay: Identifiable {
    public let date: String
    public let score: Double
    public let samples: Int
    public var id: String { date }
    public var level: ActivityLevel { ActivityLevel(score: score) }
}

public enum ActivityStorageError: Error { case unavailable }

/// Stores normalized quota samples, never raw CLI replies, accounts or credentials.
/// All SQLite work runs on this actor, away from the UI's main actor.
public actor ActivityStore {
    private var database: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private struct Reading: Codable {
        let remaining: Double
        let reset: Double?
    }
    public init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            sqlite3_close(database); database = nil; throw ActivityStorageError.unavailable
        }
        sqlite3_busy_timeout(database, 1000)
        let schema = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS samples (
          id INTEGER PRIMARY KEY, provider TEXT NOT NULL, at REAL NOT NULL,
          day TEXT NOT NULL, readings TEXT NOT NULL, score REAL NOT NULL);
        CREATE INDEX IF NOT EXISTS samples_provider_date ON samples(provider, at);
        CREATE TABLE IF NOT EXISTS baselines (provider TEXT PRIMARY KEY, sample_id INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS notice_baselines (provider TEXT PRIMARY KEY, at REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS notice_seen (provider TEXT NOT NULL, key TEXT NOT NULL, PRIMARY KEY(provider,key));
        """
        guard sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(database); database = nil; throw ActivityStorageError.unavailable
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    deinit { sqlite3_close(database) }
    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw ActivityStorageError.unavailable }
        return statement
    }
    private func bind(_ string: String, _ index: Int32, _ statement: OpaquePointer) {
        _ = string.withCString { sqlite3_bind_text(statement, index, $0, -1, transient) }
    }
    private func text(_ statement: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }
    private func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public func resetBaseline(_ provider: Provider) throws {
        let query = try prepare("DELETE FROM baselines WHERE provider=?")
        defer { sqlite3_finalize(query) }
        bind(provider.id, 1, query)
        guard sqlite3_step(query) == SQLITE_DONE else { throw ActivityStorageError.unavailable }
    }
    public func resetNoticeBaseline(_ provider: Provider) throws {
        let query = try prepare("DELETE FROM notice_baselines WHERE provider=?")
        defer { sqlite3_finalize(query) }; bind(provider.id, 1, query)
        guard sqlite3_step(query) == SQLITE_DONE else { throw ActivityStorageError.unavailable }
    }
    private func noticeKeys(_ event: PublicReset) -> [String] { ["event:" + event.id, "source:" + event.noticeKey] }
    public func noticeCandidates(_ events: [PublicReset], for provider: Provider, now: Date = Date(), suppress: Bool = false) throws -> [PublicReset] {
        let baseline = try prepare("SELECT at FROM notice_baselines WHERE provider=?")
        bind(provider.id, 1, baseline)
        let step = sqlite3_step(baseline)
        guard step == SQLITE_ROW || step == SQLITE_DONE else { sqlite3_finalize(baseline); throw ActivityStorageError.unavailable }
        let started = step == SQLITE_ROW ? Date(timeIntervalSince1970: sqlite3_column_double(baseline, 0)) : nil
        sqlite3_finalize(baseline)
        if started == nil {
            // Commit initial seen keys before marking a baseline complete; a crash cannot
            // turn the first old archive into a burst of notifications on the next launch.
            try acknowledgeNotices(events, for: provider)
            let insert = try prepare("INSERT OR REPLACE INTO notice_baselines(provider,at) VALUES(?,?)")
            defer { sqlite3_finalize(insert) }; bind(provider.id, 1, insert); sqlite3_bind_double(insert, 2, now.timeIntervalSince1970)
            guard sqlite3_step(insert) == SQLITE_DONE else { throw ActivityStorageError.unavailable }
            return []
        }
        if suppress { try acknowledgeNotices(events, for: provider); return [] }
        var candidates: [PublicReset] = [], batchKeys = Set<String>()
        for event in events where event.date >= started!.addingTimeInterval(-300) && event.date <= now {
            guard batchKeys.insert(event.noticeKey).inserted else { continue }
            let query = try prepare("SELECT 1 FROM notice_seen WHERE provider=? AND key IN (?,?) LIMIT 1")
            bind(provider.id, 1, query)
            let keys = noticeKeys(event); bind(keys[0], 2, query); bind(keys[1], 3, query)
            let result = sqlite3_step(query); sqlite3_finalize(query)
            guard result == SQLITE_ROW || result == SQLITE_DONE else { throw ActivityStorageError.unavailable }
            if result == SQLITE_DONE { candidates.append(event) }
        }
        return candidates
    }
    public func acknowledgeNotices(_ events: [PublicReset], for provider: Provider) throws {
        guard sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { throw ActivityStorageError.unavailable }
        var committed = false
        defer { if !committed { sqlite3_exec(database, "ROLLBACK", nil, nil, nil) } }
        let insert = try prepare("INSERT OR IGNORE INTO notice_seen(provider,key) VALUES(?,?)")
        defer { sqlite3_finalize(insert) }
        for event in events {
            for key in noticeKeys(event) {
                sqlite3_reset(insert); sqlite3_clear_bindings(insert)
                bind(provider.id, 1, insert); bind(key, 2, insert)
                guard sqlite3_step(insert) == SQLITE_DONE else { throw ActivityStorageError.unavailable }
            }
        }
        guard sqlite3_exec(database, "COMMIT", nil, nil, nil) == SQLITE_OK else { throw ActivityStorageError.unavailable }
        committed = true
    }
    public func record(_ snapshot: Snapshot, for provider: Provider, at date: Date = Date(), calendar: Calendar = .current) throws {
        // Use one window per model group: short/primary when present, otherwise the
        // returned fallback. Never sum a group's weekly and short-window usage.
        let grouped = Dictionary(grouping: snapshot.windows, by: \.group)
        var readings: [String: Reading] = [:]
        for (group, windows) in grouped {
            guard let chosen = windows.first(where: { $0.id.hasSuffix("/primary") || $0.label == "5 小时" }) ?? windows.first else { continue }
            let key = group + "\u{001f}" + chosen.label
            readings[key] = Reading(remaining: chosen.remaining, reset: chosen.reset?.timeIntervalSince1970)
        }
        guard !readings.isEmpty else { return }
        let previous = try prepare("SELECT at, day, readings FROM samples WHERE id=(SELECT sample_id FROM baselines WHERE provider=?)")
        bind(provider.id, 1, previous)
        var score = 0.0
        let today = dayKey(date, calendar: calendar)
        if sqlite3_step(previous) == SQLITE_ROW {
            let elapsed = date.timeIntervalSince1970 - sqlite3_column_double(previous, 0)
            // A restart/long sleep and a date boundary start a new baseline. Unknown
            // intervals do not become invented usage or get assigned to the wrong day.
            if elapsed >= 30, elapsed <= 6 * 60, text(previous, 1) == today,
               let data = text(previous, 2).data(using: .utf8),
               let before = try? JSONDecoder().decode([String: Reading].self, from: data) {
                for (key, reading) in readings {
                    guard let old = before[key], old.reset == reading.reset else { continue }
                    score += max(0, old.remaining - reading.remaining)
                }
            } else if elapsed >= 0 && elapsed < 30 {
                sqlite3_finalize(previous)
                return // Rapid manual refreshes do not inflate sampling counts.
            }
        }
        sqlite3_finalize(previous)
        let encoded = String(decoding: try JSONEncoder().encode(readings), as: UTF8.self)
        guard sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { throw ActivityStorageError.unavailable }
        var committed = false
        defer { if !committed { sqlite3_exec(database, "ROLLBACK", nil, nil, nil) } }
        let insert = try prepare("INSERT INTO samples(provider,at,day,readings,score) VALUES(?,?,?,?,?)")
        defer { sqlite3_finalize(insert) }
        bind(provider.id, 1, insert); sqlite3_bind_double(insert, 2, date.timeIntervalSince1970)
        bind(today, 3, insert); bind(encoded, 4, insert); sqlite3_bind_double(insert, 5, score)
        guard sqlite3_step(insert) == SQLITE_DONE else { throw ActivityStorageError.unavailable }
        let id = sqlite3_last_insert_rowid(database)
        let baseline = try prepare("INSERT OR REPLACE INTO baselines(provider,sample_id) VALUES(?,?)")
        defer { sqlite3_finalize(baseline) }
        bind(provider.id, 1, baseline); sqlite3_bind_int64(baseline, 2, id)
        guard sqlite3_step(baseline) == SQLITE_DONE else { throw ActivityStorageError.unavailable }
        let trim = try prepare("DELETE FROM samples WHERE at < ?")
        defer { sqlite3_finalize(trim) }
        sqlite3_bind_double(trim, 1, date.addingTimeInterval(-366 * 86400).timeIntervalSince1970)
        guard sqlite3_step(trim) == SQLITE_DONE, sqlite3_exec(database, "COMMIT", nil, nil, nil) == SQLITE_OK else { throw ActivityStorageError.unavailable }
        committed = true
    }
    public func days(for provider: Provider) throws -> [ActivityDay] {
        let query = try prepare("SELECT day,SUM(score),COUNT(*) FROM samples WHERE provider=? GROUP BY day ORDER BY day")
        defer { sqlite3_finalize(query) }
        bind(provider.id, 1, query)
        var days: [ActivityDay] = []
        var result = sqlite3_step(query)
        while result == SQLITE_ROW {
            days.append(ActivityDay(date: text(query, 0), score: sqlite3_column_double(query, 1), samples: Int(sqlite3_column_int(query, 2))))
            result = sqlite3_step(query)
        }
        guard result == SQLITE_DONE else { throw ActivityStorageError.unavailable }
        return days
    }
}
