import AppKit
import SwiftUI
import QuotaCore
import Combine

@MainActor final class ServiceState: ObservableObject, Identifiable {
    nonisolated let provider: Provider
    nonisolated var id: String { provider.id }
    @Published var machine = ConnectionMachine()
    @Published var path: String?
    @Published var snapshot: Snapshot?
    @Published var detail = ""
    @Published var enabled: Bool
    @Published var lastAttempt: Date?
    var task: Task<Void, Never>?
    @Published var activityDays: [ActivityDay] = []
    @Published var storageIssue: String?
    private let activityStore: ActivityStore?
    private var resetActivityBaseline = false
    var failures = 0
    var nextRefresh = Date.distantPast
    var actionDirectory: URL?
    init(_ provider: Provider, activityStore: ActivityStore?) {
        self.provider = provider
        self.activityStore = activityStore
        storageIssue = activityStore == nil ? "本地活跃度数据库无法打开；额度查询仍可使用。" : nil
        enabled = UserDefaults.standard.bool(forKey: provider.id + ".enabled")
        detect()
        Task { activityDays = (try? await activityStore?.days(for: provider)) ?? [] }
    }
    func detect() {
        guard !machine.phase.busy else { return }
        path = CLIResolver.resolve(provider, selected: UserDefaults.standard.string(forKey: provider.id + ".path"))
        machine.detect(found: path != nil)
        detail = path == nil ? "安装官方 \(provider.executable)，或选择已有 CLI。" : "已找到官方 CLI；验证后开始显示额度。"
    }
    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: provider.id + ".enabled")
    }
    func selectPath() {
        guard !machine.phase.busy else { return }
        let panel = NSOpenPanel()
        panel.title = "选择 \(provider.executable) 可执行文件"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            guard FileManager.default.isExecutableFile(atPath: url.path) else {
                machine.finish(.launch); detail = QuotaError.launch.localizedDescription; return
            }
            UserDefaults.standard.set(url.path, forKey: provider.id + ".path")
            snapshot = nil; resetActivityBaseline = true; setEnabled(false); detect()
        }
    }
    func useDefaultPath() {
        guard !machine.phase.busy else { return }
        UserDefaults.standard.removeObject(forKey: provider.id + ".path")
        snapshot = nil; resetActivityBaseline = true; setEnabled(false); detect()
    }
    func refresh(manual: Bool = true) {
        guard task == nil, !machine.phase.busy else { return }
        if !manual && (!enabled || nextRefresh > Date()) { return }
        detect()
        guard let path else { setEnabled(false); return }
        guard machine.begin(.verifying) else { return }
        lastAttempt = Date(); detail = "正在通过官方 CLI 验证额度…"
        task = Task {
            defer { task = nil }
            do {
                let result = try await CLIClient().fetch(provider, path: path)
                try Task.checkCancellation()
                snapshot = result; machine.finish(verified: true)
                setEnabled(true); failures = 0
                nextRefresh = Date().addingTimeInterval(3 * 60)
                detail = "连接正常"
                if let activityStore {
                    do {
                        if resetActivityBaseline {
                            try await activityStore.resetBaseline(provider)
                            resetActivityBaseline = false
                        }
                        try await activityStore.record(result, for: provider)
                        activityDays = try await activityStore.days(for: provider)
                        storageIssue = nil
                    } catch { storageIssue = "活跃度记录暂时无法保存；额度查询正常。" }
                }
            } catch {
                let issue = Task.isCancelled ? QuotaError.cancelled : (error as? QuotaError ?? .launch)
                machine.finish(issue); detail = issue.localizedDescription
                failures += 1
                nextRefresh = Date().addingTimeInterval(min(3600, 180 * pow(2, Double(min(failures, 5)))))
                if issue == .login || issue == .unsupported { setEnabled(false) }
            }
        }
    }
    func cancel() {
        task?.cancel()
        if let directory = actionDirectory {
            // The terminal helper owns its child PID and performs group cleanup.
            FileManager.default.createFile(atPath: directory.appendingPathComponent("cancel").path, contents: Data())
            detail = "正在结束终端任务…"
        }
    }
    func action(install: Bool) {
        guard task == nil, !machine.phase.busy else { return }
        if !install && path == nil { detect(); return }
        guard machine.begin(install ? .installing : .signingIn) else { return }
        setEnabled(false)
        resetActivityBaseline = true
        detail = install ? "正在准备官方安装器…" : "请在终端完成官方登录；不要输入模型提示词。"
        task = Task {
            var directory: URL?
            defer {
                if let directory { try? FileManager.default.removeItem(at: directory) }
                actionDirectory = nil; task = nil
            }
            do {
                let base = FileManager.default.temporaryDirectory.appendingPathComponent("quota-action-" + UUID().uuidString)
                directory = base
                try FileManager.default.createDirectory(at: base.appendingPathComponent("work"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                actionDirectory = base
                let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/QuotaAction")
                guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw QuotaError.launch }
                var arguments: [String]
                if install {
                    var request = URLRequest(url: provider.installer)
                    request.timeoutInterval = 45
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                          let host = http.url?.host, ["chatgpt.com", "antigravity.google"].contains(host) else { throw QuotaError.network }
                    var data = Data()
                    for try await byte in bytes {
                        guard data.count < 2 * 1024 * 1024 else { throw QuotaError.outputLimit }
                        data.append(byte)
                    }
                    guard !data.isEmpty else { throw QuotaError.network }
                    let script = base.appendingPathComponent("official-installer.sh")
                    try data.write(to: script, options: .atomic)
                    arguments = ["/bin/bash", script.path]
                    // The bootstrap script accepts only --dir and --help. Do not pass
                    // flags documented for a different installation stage/version.
                } else {
                    arguments = [path!] + (provider == .codex ? ["login"] : [])
                }
                try Task.checkCancellation()
                let command = base.appendingPathComponent("连接额度观察.command")
                func quote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
                let script = "#!/bin/zsh\nexec " + ([helper.path, base.path] + arguments).map(quote).joined(separator: " ") + "\n"
                try script.write(to: command, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
                guard NSWorkspace.shared.open(command) else { throw QuotaError.launch }
                detail = install ? "官方安装器已在终端打开。安装通常位于 ~/.local/bin；可能修改 shell 配置。" : "等待官方登录。Codex 完成后会退出；agy 登录后请按 Ctrl+C，再点击验证额度。"
                let started = Date()
                var cancelStarted: Date?
                while !FileManager.default.fileExists(atPath: base.appendingPathComponent("result").path) {
                    // Keep the directory alive until the helper acknowledges cancellation.
                    if Task.isCancelled || Date().timeIntervalSince(started) > 910 {
                        if cancelStarted == nil { cancelStarted = Date() }
                        FileManager.default.createFile(atPath: base.appendingPathComponent("cancel").path, contents: Data())
                        if Date().timeIntervalSince(cancelStarted!) > 5 { throw QuotaError.cancelled }
                    }
                    await Task.detached { try? await Task.sleep(nanoseconds: 300_000_000) }.value
                }
                let code = try String(contentsOf: base.appendingPathComponent("result"), encoding: .utf8)
                let stopped = code != "0"
                machine.finish()
                detect()
                if Task.isCancelled { machine.finish(.cancelled); detail = QuotaError.cancelled.localizedDescription }
                else if stopped && install { machine.finish(.launch); detail = "安装未完成。可重试或选择已有 CLI。" }
                else { detail = install ? "安装任务已结束。检测路径后，请登录或验证额度。" : "登录任务已结束。请点击“验证额度”确认连接。" }
            } catch {
                let issue = Task.isCancelled ? QuotaError.cancelled : (error as? QuotaError ?? .network)
                machine.finish(issue); detail = issue.localizedDescription
            }
        }
    }
}

@MainActor final class AppModel: ObservableObject {
    let services: [ServiceState]
    @Published var welcomed = UserDefaults.standard.bool(forKey: "welcomed")
    @Published var automatic = !UserDefaults.standard.bool(forKey: "automaticDisabled")
    private var timer: Timer?
    private var subscriptions = Set<AnyCancellable>()
    let resetFeeds = Provider.allCases.map(ResetFeedState.init)
    let notices: ResetNoticeController
    private var noticeChecks: [Provider: Task<Void, Never>] = [:]
    private var nextNoticeCheck = Date.distantPast
    private var noticeSetup: Task<Void, Never>?
    func startNotices() {
        guard welcomed, noticeSetup == nil else { return }
        noticeSetup = Task { [weak self] in
            guard let self else { return }
            await notices.configure()
            pollNotices()
            noticeSetup = nil
        }
    }
    private func pollNotices() {
        guard welcomed, notices.enabled, Date() >= nextNoticeCheck else { return }
        nextNoticeCheck = Date().addingTimeInterval(180)
        for feed in resetFeeds where noticeChecks[feed.provider] == nil {
            noticeChecks[feed.provider] = Task { [weak self] in
                defer { self?.noticeChecks[feed.provider] = nil }
                await feed.refresh(force: true)
            }
        }
    }
    @Published var globalRefreshID = 0
    func refreshAll() {
        services.filter { $0.enabled }.forEach { $0.refresh() }
        globalRefreshID += 1
    }
    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("QuotaObserver")
        let store = try? ActivityStore(url: directory.appendingPathComponent("activity.sqlite"))
        notices = ResetNoticeController(store: store)
        services = Provider.allCases.map { ServiceState($0, activityStore: store) }
        for feed in resetFeeds {
            let provider = feed.provider
            feed.onUpdate = { [weak self] events in await self?.notices.observe(events, provider: provider) }
        }
        for service in services {
            service.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.welcomed else { return }
                if self.automatic { self.services.forEach { $0.refresh(manual: false) } }
                self.pollNotices()
            }
        }
        if welcomed && automatic { services.forEach { $0.refresh(manual: false) } }
    }
    func acceptWelcome() { welcomed = true; UserDefaults.standard.set(true, forKey: "welcomed"); startNotices() }
    func setAutomatic(_ value: Bool) { automatic = value; UserDefaults.standard.set(!value, forKey: "automaticDisabled") }
    func stop() { services.forEach { $0.cancel() }; timer?.invalidate(); noticeSetup?.cancel(); noticeChecks.values.forEach { $0.cancel() } }
}

@MainActor final class ResetFeedState: ObservableObject, Identifiable {
    nonisolated let provider: Provider
    nonisolated var id: String { provider.rawValue }
    @Published var events: [PublicReset] = []
    @Published var loading = false
    @Published var issue: String?
    @Published var updated: Date?
    private var attempted: Date?
    var onUpdate: (([PublicReset]) async -> Void)?
    init(_ provider: Provider) { self.provider = provider }
    func refresh(force: Bool = false) async {
        guard !loading else { return }
        if let attempted, Date().timeIntervalSince(attempted) < (force ? 60 : 900) { return }
        loading = true; attempted = Date()
        defer { loading = false }
        do {
            events = try await PublicResetFeed.fetch(provider)
            issue = nil; updated = Date()
            await onUpdate?(events)
        } catch {
            if Task.isCancelled { attempted = nil; return }
            issue = "记录暂时无法更新"
        }
    }
}
