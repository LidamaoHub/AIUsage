import AppKit
import UserNotifications
import CryptoKit
import QuotaCore

@MainActor final class ResetNoticeController: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var enabled = !UserDefaults.standard.bool(forKey: "resetNotificationsDisabled")
    @Published private(set) var status = ""
    @Published private(set) var changing = false
    private let store: ActivityStore?
    private let center = UNUserNotificationCenter.current()
    private var processing = Set<Provider>()
    init(store: ActivityStore?) {
        self.store = store
        super.init()
        center.delegate = self
    }
    func configure() async {
        guard enabled else { return }
        guard store != nil else { status = "本地通知记录不可用，已暂停提醒"; return }
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            do { _ = try await center.requestAuthorization(options: [.alert]) }
            catch { status = "无法申请系统通知权限"; return }
        }
        let current = await center.notificationSettings()
        status = current.authorizationStatus == .denied ? "请在系统设置的通知中允许额度观察" : ""
    }
    func setEnabled(_ value: Bool) async {
        guard !changing, value != enabled else { return }
        changing = true; defer { changing = false }
        if value {
            do { for provider in Provider.allCases { try await store?.resetNoticeBaseline(provider) } }
            catch { status = "无法保存通知设置"; return }
        } else { center.removeAllPendingNotificationRequests() }
        enabled = value
        UserDefaults.standard.set(!value, forKey: "resetNotificationsDisabled")
        if value { await configure() }
    }
    func observe(_ events: [PublicReset], provider: Provider) async {
        guard let store, processing.insert(provider).inserted else { return }
        defer { processing.remove(provider) }
        do {
            let settings = await center.notificationSettings()
            let permitted = enabled && (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
            if enabled && settings.authorizationStatus == .denied { status = "请在系统设置的通知中允许额度观察" }
            // Disabled/denied events become seen, not a backlog for a later permission change.
            let candidates = try await store.noticeCandidates(events, for: provider, suppress: !permitted)
            for event in candidates.sorted(by: { $0.date < $1.date }) {
                guard enabled else { break }
                let content = UNMutableNotificationContent()
                content.title = "\(provider.name) · \(event.kind)\(event.planned ? "预告" : "")"
                content.subtitle = event.author.isEmpty ? event.sourceName : event.author
                content.body = String((event.quotation.isEmpty ? event.summary : event.quotation).prefix(180))
                if content.body.isEmpty { content.body = "有新的公开重置公告，点击查看原帖。" }
                content.userInfo = ["source": event.source.absoluteString]
                let digest = SHA256.hash(data: Data((provider.id + event.noticeKey).utf8)).map { String(format: "%02x", $0) }.joined()
                try await center.add(UNNotificationRequest(identifier: "reset-" + digest, content: content, trigger: nil))
                try await store.acknowledgeNotices([event], for: provider)
            }
            if permitted { status = "" }
        } catch { status = "通知暂时无法投递，将在下次检查时重试" }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let raw = response.notification.request.content.userInfo["source"] as? String,
           let url = PublicResetFeed.safeURL(raw) {
            Task { @MainActor in NSWorkspace.shared.open(url) }
        }
        completionHandler()
    }
}
