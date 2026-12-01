import Foundation

public struct PublicReset: Identifiable, Equatable {
    public let id: String
    public let date: Date
    public let kind: String
    public let source: URL
    public let status: String
    public var author = ""
    public var summary = ""
    public var quotation = ""
    public var sourceName = "Codex Reset"
    public var planned = false

    public var noticeKey: String {
        let components = source.pathComponents
        if let index = components.firstIndex(of: "status"), components.indices.contains(index + 1) {
            return kind + ":post:" + components[index + 1]
        }
        var url = URLComponents(url: source, resolvingAgainstBaseURL: false)!
        url.query = nil; url.fragment = nil
        return kind + ":" + (url.string ?? source.absoluteString).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

public enum PublicResetFeed {
    public static func fetch(_ provider: Provider) async throws -> [PublicReset] {
        if provider == .antigravity {
            return try parse(await download("https://geminireset.com/feed.xml"), provider: provider)
        }
        // History and explicitly scheduled announcements are different feeds. Ignore watches/odds.
        let history = try await download("https://codexreset.dev/api/history?lang=zh")
        let plans = try await download("https://codex-resets.com/api/v1/status")
        let events = try parse(history, provider: provider) + parseScheduled(plans)
        var seen = Set<String>()
        return events.sorted { $0.date > $1.date }.filter { seen.insert($0.noticeKey).inserted }
    }
    private static func download(_ raw: String) async throws -> Data {
        let url = URL(string: raw)!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil; configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url); request.timeoutInterval = 20
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https", http.url?.host == url.host else { throw QuotaError.network }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2 * 1024 * 1024 else { throw QuotaError.outputLimit }
            data.append(byte)
        }
        return data
    }
    public static func parse(_ data: Data, provider: Provider, now: Date = Date()) throws -> [PublicReset] {
        if provider == .antigravity {
            let delegate = ResetRSSParser(now: now)
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false; parser.delegate = delegate
            guard parser.parse() else { throw QuotaError.malformed }
            return delegate.events.sorted { $0.date > $1.date }
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["events"] as? [[String: Any]] else { throw QuotaError.malformed }
        return rows.prefix(500).compactMap { row in
            guard let kind = row["type"] as? String, ["banked_reset", "global_reset"].contains(kind),
                  let state = row["status"] as? String, ["recorded", "verified", "confirmed"].contains(state),
                  let date = QuotaParser.date((row["announced_at"] as? String) ?? (row["effective_at"] as? String)), date <= now,
                  let raw = row["source_url"] as? String, let source = safeURL(raw),
                  let id = row["id"] as? String else { return nil }
            var event = PublicReset(id: id, date: date, kind: kind == "banked_reset" ? "重置卡发放" : "额度重置", source: source, status: state == "recorded" ? "收录" : "已核实")
            event.author = clean(row["source_author"] as? String ?? "", limit: 100)
            event.summary = clean(row["summary"] as? String ?? "", limit: 600)
            event.quotation = clean(row["evidence_text"] as? String ?? "", limit: 1500)
            return event
        }.sorted { $0.date > $1.date }
    }
    public static func parseScheduled(_ data: Data, now: Date = Date()) throws -> [PublicReset] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any], payload.keys.contains("scheduled_reset") else { throw QuotaError.malformed }
        guard let row = payload["scheduled_reset"] as? [String: Any] else { return [] }
        guard row["status"] as? String == "scheduled", let kind = row["reset_type"] as? String,
              ["regular", "banked"].contains(kind), let id = row["id"] as? String,
              let date = QuotaParser.date(row["announced_at"]), date <= now,
              let origin = row["source"] as? [String: Any], origin["type"] as? String == "x_post",
              let raw = origin["url"] as? String, let source = safeURL(raw) else { return [] }
        var event = PublicReset(id: id, date: date, kind: kind == "banked" ? "重置卡发放" : "额度重置", source: source, status: "预告")
        event.author = clean(origin["author"] as? String ?? "", limit: 100)
        event.quotation = clean(row["text"] as? String ?? "", limit: 1500)
        event.sourceName = "Codex Resets"; event.planned = true
        return [event]
    }
    public static func safeURL(_ string: String) -> URL? {
        guard let url = URL(string: string), url.scheme == "https", let host = url.host,
              ["x.com", "twitter.com", "geminireset.com", "codexreset.dev", "codex-resets.com"].contains(host),
              url.user == nil, url.password == nil else { return nil }
        return url
    }
    static func clean(_ string: String, limit: Int) -> String {
        String(string.filter { !$0.isNewline && !$0.isWhitespace ? !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) : true }.prefix(limit))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class ResetRSSParser: NSObject, XMLParserDelegate {
    let now: Date
    var events: [PublicReset] = []
    var item: [String: String]?
    var text = ""
    init(now: Date) { self.now = now }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "item" { item = [:] }
        text = ""
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { text += String(decoding: data, as: UTF8.self) }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard item != nil else { return }
        if ["category", "pubDate", "link", "guid", "description"].contains(name) { item?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if name == "item" {
            defer { item = nil }
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            guard let category = item?["category"], ["Confirmed reset", "Reset promised"].contains(category),
                  let raw = item?["pubDate"], let date = formatter.date(from: raw), date <= now,
                  let link = item?["link"], let fallback = PublicResetFeed.safeURL(link) else { return }
            let description = item?["description"] ?? ""
            let match = description.range(of: "https://(?:x|twitter)\\.com/[A-Za-z0-9_]+/status/[0-9]+", options: .regularExpression)
            let source = match.flatMap { PublicResetFeed.safeURL(String(description[$0])) } ?? fallback
            var event = PublicReset(id: item?["guid"] ?? link, date: date, kind: "额度重置", source: source, status: category == "Reset promised" ? "预告" : "公告")
            event.planned = category == "Reset promised"; event.sourceName = "GeminiReset"
            if let author = description.range(of: "@[A-Za-z0-9_]+", options: .regularExpression, range: description.range(of: "”", options: .backwards).map { $0.upperBound..<description.endIndex }) {
                event.author = String(description[author])
            }
            event.summary = PublicResetFeed.clean(description.components(separatedBy: "\n\n").first ?? "", limit: 600)
            if let first = description.firstIndex(of: "“"), let last = description.lastIndex(of: "”"), first < last {
                event.quotation = PublicResetFeed.clean(String(description[description.index(after: first)..<last]), limit: 1500)
            }
            events.append(event)
        }
    }
}
public struct ActivityGridDay: Identifiable {
    public let date: Date
    public let key: String
    public let future: Bool
    public var id: String { key }
}

public enum ActivityGrid {
    public static func days(ending now: Date = Date(), weeks: Int = 26, calendar input: Calendar = .current) -> [ActivityGridDay] {
        var calendar = input
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)
        let monday = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: today)!
        let start = calendar.date(byAdding: .day, value: -(max(1, weeks) - 1) * 7, to: monday)!
        return (0..<(max(1, weeks) * 7)).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: start)!
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return ActivityGridDay(date: date, key: String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!), future: date > today)
        }
    }
}
