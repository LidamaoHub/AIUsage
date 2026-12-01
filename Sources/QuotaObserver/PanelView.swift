import SwiftUI
import AppKit
import QuotaCore

struct SetupPanelView: View {
    @ObservedObject var model: AppModel
    var expanded: Bool = false
    var contentHeight: CGFloat? = nil
    var showSetup: () -> Void
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "chart.bar.xaxis").font(.system(size: 22, weight: .medium)).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 3) {
                    Text("额度观察").font(.system(size: 18, weight: .semibold))
                    Text("留意额度，专注创造").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.services.filter { $0.enabled }.forEach { $0.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("刷新已连接的服务").accessibilityLabel("刷新额度")
                Button(action: showSetup) { Image(systemName: "slider.horizontal.3") }
                    .help("连接与设置").accessibilityLabel("连接与设置")
            }.buttonStyle(.borderless).padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !model.welcomed {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("你的额度，一眼可见").font(.title2.weight(.semibold))
                            Text("通过 Codex 和 Antigravity 官方 CLI 查看剩余额度。安装和登录由你发起，账号与续期交给官方管理。")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Label("不读取聊天、账号文件或钥匙串", systemImage: "lock.shield")
                                .font(.callout).foregroundStyle(.teal)
                            Button("开始连接") { model.acceptWelcome() }.buttonStyle(.borderedProminent).tint(.teal)
                        }.padding(.bottom, 6)
                    }
                    ForEach(model.services) { service in
                        ServiceView(service: service, setup: expanded || !model.welcomed)
                        if service.provider == .codex { Divider() }
                    }
                    if expanded {
                        Divider()
                        ResetNotificationSettings(controller: model.notices)
                        Toggle("每 3 分钟自动采样", isOn: Binding(get: { model.automatic }, set: model.setAutomatic))
                        Text("仅自动刷新验证成功的服务。失败后逐步延长间隔，最长 60 分钟；需要重新登录时暂停。关闭此窗口后仍驻留菜单栏。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Label("活跃度保存在本机 SQLite，不保存账号回复", systemImage: "lock")
                            .font(.caption).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("AIUsage · © 2026 LidamaoHub · 不提供担保")
                                .font(.caption2).foregroundStyle(.secondary)
                            HStack(spacing: 14) {
                                Button("AGPLv3 许可证") {
                                    if let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil) {
                                        NSWorkspace.shared.open(url)
                                    }
                                }.buttonStyle(.link)
                                Link("源代码", destination: URL(string: "https://github.com/LidamaoHub/AIUsage")!)
                            }.font(.caption)
                        }
                    }
                }.padding(20)
            }
            Divider()
            HStack {
                Image(systemName: "checkmark.shield").foregroundStyle(.secondary)
                Text("官方 CLI · 本机查询").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("退出") { model.stop(); NSApp.terminate(nil) }.buttonStyle(.borderless).font(.caption)
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: expanded ? 520 : 410, height: contentHeight ?? (expanded ? 720 : 610))
        .background { if reduceTransparency { Color(nsColor: .windowBackgroundColor) } else { Rectangle().fill(.regularMaterial) } }
    }
}

struct ServiceView: View {
    @ObservedObject var service: ServiceState
    let setup: Bool
    var tint: Color { service.provider == .codex ? .teal : .indigo }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: service.provider == .codex ? "terminal" : "sparkle")
                    .font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
                    .frame(width: 34, height: 34).background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(service.provider.name).font(.system(size: 16, weight: .semibold))
                    if let plan = service.snapshot?.plan { Text(plan).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                status
            }
            if let snapshot = service.snapshot {
                if service.machine.phase != .ready {
                    Label("当前显示上次成功的数据", systemImage: "clock.arrow.circlepath")
                        .font(.caption).foregroundStyle(.orange)
                }
                ForEach(snapshot.windows) { window in QuotaRow(window: window, tint: tint) }
                if snapshot.windows.isEmpty { Text("官方未提供百分比窗口").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(snapshot.credits.enumerated()), id: \.offset) { _, credit in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(credit.group) · Credits").font(.caption.weight(.medium))
                        if credit.unlimited == true { Text("无限额").font(.callout) }
                        else if let balance = credit.balance { Text(balance).font(.callout.monospacedDigit()) }
                        else if let has = credit.hasCredits { Text(has ? "有可用 credits（未提供数量）" : "无可用 credits").font(.callout) }
                        else { Text("未提供余额").font(.callout) }
                    }
                }
                if let count = snapshot.resetCount { Text("可用额度重置次数：\(count)").font(.callout) }
                Text(service.provider == .codex ? "Credits 与重置次数为独立指标；未推算现金余额。" : "此 /usage 结果未提供金额余额。")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("更新于 \(snapshot.date.formatted(date: .abbreviated, time: .standard))")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(service.path == nil ? "连接官方 CLI" : "等待额度验证").font(.callout.weight(.medium))
                    Text("连接后显示真实模型组、剩余比例与重置时间。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if service.machine.phase != .ready || setup {
                Text(service.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if service.machine.phase.busy {
                HStack { ProgressView().controlSize(.small); Text(busyLabel).font(.caption); Spacer(); Button("取消") { service.cancel() } }
            } else if service.snapshot == nil || setup || service.machine.phase != .ready {
                HStack(spacing: 8) {
                    if service.path == nil {
                        Button("安装官方 CLI") { service.action(install: true) }.buttonStyle(.borderedProminent).tint(tint)
                    } else {
                        Button("验证额度") { service.refresh() }.buttonStyle(.borderedProminent).tint(tint)
                        Button("官方登录") { service.action(install: false) }.buttonStyle(.bordered)
                    }
                    Menu {
                        Button("选择 CLI 文件…") { service.selectPath() }
                        Button("重新检测") { service.detect() }
                        Button("使用标准安装位置") { service.useDefaultPath() }
                        if service.path != nil { Button("运行官方更新安装器") { service.action(install: true) } }
                        Button("打开官方安装说明") {
                            NSWorkspace.shared.open(URL(string: service.provider == .codex ? "https://learn.chatgpt.com/docs/codex/cli" : "https://antigravity.google/docs/getting-started?tab=cli")!)
                        }
                        if service.enabled { Button("暂停此服务自动刷新") { service.setEnabled(false) } }
                    } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize().help("路径、检测与官方帮助")
                }.controlSize(.small)
                if setup {
                    Text(service.path ?? "未检测到 \(service.provider.executable)")
                        .font(.caption2).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
                    Text(service.path == nil ? "点击安装后将下载并在终端运行官方脚本；无需管理员权限或 Homebrew。可随时取消。" : "登录会在终端中运行官方 CLI，可能打开浏览器。已有登录可直接验证。")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    var busyLabel: String {
        switch service.machine.phase { case .installing: return "等待安装完成"; case .signingIn: return "等待官方登录"; default: return "正在查询额度" }
    }
    var status: some View {
        let label: String
        let symbol: String
        switch service.machine.phase {
        case .ready: label = "已连接"; symbol = "checkmark.circle.fill"
        case .failed: label = "需要处理"; symbol = "exclamationmark.circle"
        case .missing: label = "未安装"; symbol = "circle.dashed"
        case .detected: label = "待验证"; symbol = "circle.dotted"
        default: label = "连接中"; symbol = "ellipsis.circle"
        }
        return Label(label, systemImage: symbol).font(.caption).foregroundStyle(service.machine.phase == .ready ? tint : .secondary)
    }
}

struct QuotaRow: View {
    let window: QuotaWindow
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.group).font(.system(size: 12, weight: .medium)).lineLimit(3)
                    Text(window.label).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("剩余 \(window.remaining.formatted(.number.precision(.fractionLength(0...1))))%")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(window.remaining <= 15 ? Color.orange : Color.primary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(tint.opacity(0.12))
                    Capsule().fill(window.remaining <= 15 ? .orange : tint)
                        .frame(width: max(0, proxy.size.width * window.remaining / 100))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: window.remaining)
                }
            }.frame(height: 6).accessibilityHidden(true)
            if let reset = window.reset {
                Text("重置：\(reset.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2).foregroundStyle(.secondary)
            } else { Text("重置时间未提供").font(.caption2).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ResetNotificationSettings: View {
    @ObservedObject var controller: ResetNoticeController
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("重置公告通知", isOn: Binding(get: { controller.enabled }, set: { value in
                Task { await controller.setEnabled(value) }
            })).disabled(controller.changing)
            if !controller.status.isEmpty { Text(controller.status).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
