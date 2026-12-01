import AppKit
import SwiftUI
import QuotaCore

enum DashboardTheme {
    static let ground = Color(red: 0.043, green: 0.043, blue: 0.05)
    static let card = Color(red: 0.071, green: 0.071, blue: 0.08)
    static let border = Color(white: 0.19)
    static let muted = Color(red: 0.65, green: 0.65, blue: 0.69)
    static let cyan = Color(red: 0.32, green: 0.79, blue: 0.87)
    static let violet = Color(red: 0.66, green: 0.47, blue: 0.93)
    static let yellow = Color(red: 1, green: 0.83, blue: 0.20)
    static let rose = Color(red: 0.98, green: 0.28, blue: 0.49)
    static let pearl = Color(red: 0.85, green: 0.82, blue: 0.76)
    static let resetPink = Color(red: 0.75, green: 0.38, blue: 0.49)
    static let blue = Color(red: 0.17, green: 0.56, blue: 1)
    static let green = Color(red: 0.30, green: 0.80, blue: 0.43)
    static let palette = [cyan, violet, yellow, rose, blue]
}

struct DataCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .topLeading)
            .background(DashboardTheme.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DashboardTheme.border, lineWidth: 0.75))
    }
}

struct PanelView: View {
    @ObservedObject var model: AppModel
    var showSetup: () -> Void
    @State private var provider: Provider = .codex
    @State private var history = false
    var latestSample: Date? { model.services.compactMap { $0.snapshot?.date }.max() }
    var busy: Bool { model.services.contains { $0.machine.phase.busy } }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<3) { n in RoundedRectangle(cornerRadius: 2).fill([DashboardTheme.cyan, DashboardTheme.violet, DashboardTheme.rose][n]).frame(width: 4, height: CGFloat(8 + n * 5)) }
                }.accessibilityHidden(true)
                Text("额度观察").font(.system(size: 15, weight: .semibold))
                Spacer()
                if let latestSample {
                    Text(latestSample, format: .dateTime.hour().minute().second()).monospacedDigit()
                        .font(.system(size: 11)).foregroundStyle(DashboardTheme.muted)
                        .help("最近成功采样：\(latestSample.formatted(date: .abbreviated, time: .standard))")
                        .accessibilityLabel("最近成功采样 \(latestSample.formatted(date: .abbreviated, time: .standard))")
                }
                if busy { ProgressView().controlSize(.mini).frame(width: 14) }
                Button { model.refreshAll() } label: { Image(systemName: "arrow.clockwise").frame(width: 25, height: 25) }
                    .disabled(busy).help("全部刷新").accessibilityLabel("全部刷新")
                Button(action: showSetup) { Image(systemName: "gearshape").frame(width: 25, height: 25) }
                    .help("设置").accessibilityLabel("设置")
            }.buttonStyle(.borderless).padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(model.services) { service in AgentQuotaCard(service: service, openSetup: showSetup) }
                    }
                    DataCard {
                        VStack(alignment: .leading, spacing: 15) {
                            HStack(spacing: 6) {
                                CapsuleChoice(title: "使用活跃度", selected: !history) { history = false }
                                CapsuleChoice(title: "重置记录", selected: history) { history = true }
                                Spacer(minLength: 10)
                                HStack(spacing: 2) {
                                    ForEach(Provider.allCases) { value in
                                        CapsuleChoice(title: value.name, selected: provider == value) { provider = value }
                                    }
                                }
                            }
                            if history {
                                PublicHistoryPanel(state: model.resetFeeds.first { $0.provider == provider }!, refreshID: model.globalRefreshID)
                                    .id(provider)
                            } else {
                                ActivityWall(service: model.services.first { $0.provider == provider }!).id(provider)
                            }
                        }
                    }
                }.padding(.horizontal, 16).padding(.bottom, 16)
            }
        }
        .frame(width: 580, height: min(590, (NSScreen.main?.visibleFrame.height ?? 750) - 60))
        .background(DashboardTheme.ground).foregroundStyle(Color(white: 0.94))
        .preferredColorScheme(.dark)
    }
}

struct CapsuleChoice: View {
    let title: String
    let selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color(white: 0.95) : DashboardTheme.muted)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(selected ? Color(white: 0.19) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

struct AgentQuotaCard: View {
    @ObservedObject var service: ServiceState
    var openSetup: () -> Void
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var groups: [String] { QuotaGroupOrder.groups(service.snapshot?.windows ?? [], provider: service.provider) }
    var primaryGroups: [String] {
        service.provider == .antigravity ? groups.filter(QuotaGroupOrder.isNativeAntigravity) : Array(groups.prefix(1))
    }
    var secondaryGroups: [String] { groups.filter { !primaryGroups.contains($0) } }
    var mainWindows: [QuotaWindow] {
        guard let first = groups.first else { return [] }
        return service.snapshot?.windows.filter { $0.group == first } ?? []
    }
    var body: some View {
        DataCard {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(service.provider.name).font(.system(size: 16, weight: .semibold))
                        Spacer(minLength: 0)
                        if service.machine.phase == .ready {
                            Circle().fill(DashboardTheme.green).frame(width: 5, height: 5).accessibilityLabel("已连接")
                        } else if service.machine.phase.busy { ProgressView().controlSize(.mini) }
                        else if service.snapshot != nil { Image(systemName: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(DashboardTheme.yellow).help(service.detail) }
                    }
                    if let expiry = service.snapshot?.nextCardExpiry() {
                        Text("重置卡 · \(expiry.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())) 到期")
                            .font(.system(size: 10)).foregroundStyle(DashboardTheme.yellow).lineLimit(2)
                    }
                }
                if let snapshot = service.snapshot {
                    ForEach(Array(primaryGroups.enumerated()), id: \.element) { index, group in
                        VStack(alignment: .leading, spacing: 12) {
                            if service.provider == .antigravity || primaryGroups.count > 1 {
                                Text(group).font(.system(size: 11, weight: .medium)).foregroundStyle(DashboardTheme.muted)
                            }
                            windowRows(snapshot.windows.filter { $0.group == group }, groupIndex: index)
                        }
                    }
                    if primaryGroups.isEmpty && !snapshot.windows.isEmpty {
                        Text("原生模型额度未提供").font(.system(size: 11)).foregroundStyle(DashboardTheme.muted)
                    }
                    if !secondaryGroups.isEmpty {
                        Button {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { expanded.toggle() }
                        } label: {
                            HStack {
                                Spacer()
                                Text(service.provider == .antigravity ? "其他模型" : "其他额度组")
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            }.font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
                        }.buttonStyle(.plain).accessibilityValue(expanded ? "已展开" : "已收起")
                    }
                    if expanded {
                        ForEach(Array(secondaryGroups.enumerated()), id: \.element) { index, group in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(group).font(.system(size: 11, weight: .medium)).foregroundStyle(DashboardTheme.muted)
                                windowRows(snapshot.windows.filter { $0.group == group }, groupIndex: primaryGroups.count + index)
                            }.padding(.top, 4)
                        }
                    }
                    if snapshot.windows.isEmpty { Text("暂无额度窗口").font(.system(size: 11)).foregroundStyle(DashboardTheme.muted) }
                    if service.machine.phase != .ready && !service.machine.phase.busy {
                        Text("\(service.detail)\n上次成功 \(snapshot.date.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10)).foregroundStyle(DashboardTheme.yellow).fixedSize(horizontal: false, vertical: true)
                    }
                    if let error = service.storageIssue { Text(error).font(.system(size: 10)).foregroundStyle(DashboardTheme.yellow) }
                } else {
                    Text(service.machine.phase.busy ? "正在采样…" : service.detail)
                        .font(.system(size: 11)).foregroundStyle(DashboardTheme.muted).fixedSize(horizontal: false, vertical: true)
                    Button("连接 \(service.provider.name)", action: openSetup).font(.system(size: 11)).buttonStyle(.bordered)
                }
                if service.machine.phase.busy { Button("取消") { service.cancel() }.font(.system(size: 10)).buttonStyle(.borderless) }
            }.frame(minHeight: 214, alignment: .top)
        }
    }
    @ViewBuilder func windowRows(_ windows: [QuotaWindow], groupIndex: Int) -> some View {
        let slots = QuotaWindowSlots(windows)
        let short = slots.short
        let weekly = slots.weekly
        SegmentedQuotaRow(label: short?.label ?? "5 小时", window: short, tint: color(groupIndex, weekly: false))
        SegmentedQuotaRow(label: weekly?.label == "每周" ? "一周" : weekly?.label ?? "一周", window: weekly, tint: color(groupIndex, weekly: true))
    }
    func color(_ index: Int, weekly: Bool) -> Color {
        let base = service.provider == .codex ? 0 : 2
        return DashboardTheme.palette[(base + index * 2 + (weekly ? 1 : 0)) % DashboardTheme.palette.count]
    }
}

struct SegmentedQuotaRow: View {
    let label: String
    let window: QuotaWindow?
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.system(size: 12, weight: .medium)).lineLimit(2)
                Spacer(minLength: 4)
                if let window {
                    Text("剩余").font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
                    Text("\(window.remaining.formatted(.number.precision(.fractionLength(0...1))))%")
                        .font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(tint)
                } else { Text("—").font(.system(size: 19)).foregroundStyle(DashboardTheme.muted) }
            }
            GeometryReader { proxy in
                HStack(spacing: 3) {
                    ForEach(0..<24) { index in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(segment(index))
                            .frame(width: max(1, (proxy.size.width - 69) / 24), height: 10)
                    }
                }
            }.frame(height: 10).accessibilityHidden(true)
            if let reset = window?.reset {
                Text("恢复 \(reset.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
            } else if window == nil { Text("未提供").font(.system(size: 10)).foregroundStyle(DashboardTheme.muted) }
        }.accessibilityElement(children: .combine)
    }
    func segment(_ index: Int) -> Color {
        guard let window else { return Color(white: 0.14) }
        let fill = min(1, max(0, window.remaining / 100 * 24 - Double(index)))
        return fill > 0 ? tint.opacity(max(0.28, fill)) : Color(white: 0.20)
    }
}

struct ActivityWall: View {
    @ObservedObject var service: ServiceState
    var days: [ActivityGridDay] { ActivityGrid.days() }
    var activity: [String: ActivityDay] { Dictionary(uniqueKeysWithValues: service.activityDays.map { ($0.date, $0) }) }
    var body: some View {
        let lookup = activity
        return VStack(alignment: .leading, spacing: 12) {
            let today = days.last { !$0.future }!
            if let sample = lookup[today.key] {
                Text("今日 · \(sample.level.label)").font(.system(size: 11)).foregroundStyle(sample.score > 0 ? DashboardTheme.green : DashboardTheme.muted)
            } else { Text("今日").font(.system(size: 11)).foregroundStyle(DashboardTheme.muted) }
            CalendarWall(days: days, color: { day in lookup[day.key].map { activityColor($0.level) } }, tooltip: { day in
                "\(day.key) · \(lookup[day.key]?.level.label ?? "未采样")"
            })
            if let issue = service.storageIssue { Text(issue).font(.system(size: 11)).foregroundStyle(DashboardTheme.yellow) }
        }
    }
    func activityColor(_ level: ActivityLevel) -> Color {
        switch level {
        case .quiet: return Color(white: 0.18)
        case .active: return Color(red: 0.09, green: 0.30, blue: 0.16)
        case .veryActive: return Color(red: 0.13, green: 0.51, blue: 0.23)
        case .intense: return Color(red: 0.26, green: 0.81, blue: 0.34)
        }
    }
}

struct CalendarWall: View {
    let days: [ActivityGridDay]
    let color: (ActivityGridDay) -> Color?
    let tooltip: (ActivityGridDay) -> String
    var records: ((ActivityGridDay) -> [PublicReset])? = nil
    var body: some View {
        GeometryReader { proxy in
            let side = floor((proxy.size.width - 24 - 25 * 3) / 26)
            HStack(alignment: .top, spacing: 8) {
                VStack(spacing: 3) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in
                        Text(label).font(.system(size: 9)).foregroundStyle(DashboardTheme.muted).frame(width: 14, height: side)
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(side), spacing: 3), count: 7), spacing: 3) {
                        ForEach(days) { day in
                            if !day.future, let events = records?(day), !events.isEmpty {
                                ResetCalendarCell(events: events, side: side)
                            } else {
                            RoundedRectangle(cornerRadius: 2).fill(day.future ? .clear : color(day) ?? .clear)
                                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(day.future || color(day) != nil ? .clear : DashboardTheme.border, lineWidth: 0.75))
                                .frame(width: side, height: side)
                                .help(day.future ? "" : tooltip(day))
                                .accessibilityLabel(day.future ? "" : tooltip(day)).accessibilityHidden(day.future)
                            }
                        }
                    }
                    HStack(spacing: 0) {
                        ForEach([0, 5, 10, 15, 20, 25], id: \.self) { column in
                            Text(days[column * 7].date, format: .dateTime.month(.abbreviated))
                                .font(.system(size: 9)).foregroundStyle(DashboardTheme.muted)
                            if column != 25 { Spacer(minLength: 0) }
                        }
                    }
                }
            }
        }.frame(height: 154)
    }
}

struct PublicHistoryPanel: View {
    @ObservedObject var state: ResetFeedState
    let refreshID: Int
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    var days: [ActivityGridDay] { ActivityGrid.days(calendar: utc) }
    var eventsByDay: [String: [PublicReset]] {
        Dictionary(grouping: state.events) { event in
            let c = utc.dateComponents([.year, .month, .day], from: event.date)
            return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        }
    }
    var body: some View {
        let lookup = eventsByDay
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Link(state.provider == .codex ? "Codex Reset ↗" : "GeminiReset ↗", destination: URL(string: state.provider == .codex ? "https://codexreset.dev/" : "https://geminireset.com/")!)
                    .font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
                if state.provider == .codex {
                    Link("Codex Resets ↗", destination: URL(string: "https://codex-resets.com/")!)
                        .font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
                }
                Spacer()
                if state.loading { ProgressView().controlSize(.mini) }
                else if let issue = state.issue { Text(issue).font(.system(size: 10)).foregroundStyle(DashboardTheme.yellow) }
            }
            CalendarWall(days: days, color: { day in
                guard let events = lookup[day.key], !events.isEmpty else { return nil }
                return events.contains { $0.kind == "重置卡发放" } ? DashboardTheme.pearl : DashboardTheme.resetPink
            }, tooltip: { day in "\(day.key) UTC · \(lookup[day.key]?.map(\.kind).joined(separator: "、") ?? "无收录记录")" }, records: { lookup[$0.key] ?? [] })
            ForEach(state.events.prefix(3)) { event in
                Link(destination: event.source) {
                    HStack(spacing: 8) {
                        Circle().fill(event.kind == "重置卡发放" ? DashboardTheme.pearl : DashboardTheme.resetPink).frame(width: 5, height: 5)
                        Text(event.date, format: .dateTime.month().day()).foregroundStyle(DashboardTheme.muted).frame(width: 55, alignment: .leading)
                        Text(event.kind)
                        Spacer()
                        Text(event.status).foregroundStyle(DashboardTheme.muted)
                        Image(systemName: "arrow.up.right").foregroundStyle(DashboardTheme.muted)
                    }.font(.system(size: 11))
                }.buttonStyle(.plain).help("查看原始来源 · \(event.date.formatted(date: .abbreviated, time: .shortened))")
            }
            if state.events.isEmpty && !state.loading {
                Text(state.issue == nil ? "暂无收录记录" : "稍后可再次刷新").font(.system(size: 11)).foregroundStyle(DashboardTheme.muted)
            }
            if state.issue != nil, let updated = state.updated {
                Text("上次更新 \(updated.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
            }
        }.task { await state.refresh() }
            .onChange(of: refreshID) { _, _ in Task { await state.refresh(force: true) } }
    }
}

struct ResetCalendarCell: View {
    let events: [PublicReset]
    let side: CGFloat
    @State private var presented = false
    @State private var overCell = false
    @State private var overBubble = false
    @State private var closing: Task<Void, Never>?
    var body: some View {
        Button { closing?.cancel(); presented.toggle() } label: {
            HStack(spacing: 1) {
                if events.contains(where: { $0.kind == "重置卡发放" }) { DashboardTheme.pearl }
                if events.contains(where: { $0.kind == "额度重置" }) { DashboardTheme.resetPink }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(presented ? Color.white.opacity(0.85) : .clear, lineWidth: 1))
            .frame(width: side, height: side)
        }.buttonStyle(.plain)
            .accessibilityLabel(events.map { "\($0.kind) · \($0.status)" }.joined(separator: "，"))
            .onHover { value in
                overCell = value; closing?.cancel()
                if value { presented = true } else { scheduleClose() }
            }
            .popover(isPresented: $presented, arrowEdge: .bottom) {
                ResetEventBubble(events: events)
                    .onHover { value in overBubble = value; closing?.cancel(); if !value { scheduleClose() } }
            }
            .onDisappear { closing?.cancel() }
    }
    func scheduleClose() {
        closing = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, !overCell, !overBubble else { return }
            presented = false
        }
    }
}

struct ResetEventBubble: View {
    let events: [PublicReset]
    func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "MM/dd HH:mm 'UTC'"
        return formatter.string(from: date)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(event.kind == "重置卡发放" ? DashboardTheme.pearl : DashboardTheme.resetPink).frame(width: 8, height: 8)
                            Text(event.kind + (event.planned ? "预告" : "")).font(.system(size: 12, weight: .semibold))
                            Spacer(minLength: 4)
                            Text(timestamp(event.date)).font(.system(size: 9)).foregroundStyle(DashboardTheme.muted)
                        }
                        if !event.author.isEmpty { Text(event.author).font(.system(size: 11)).foregroundStyle(DashboardTheme.muted).lineLimit(2) }
                        Text(event.quotation.isEmpty ? (event.summary.isEmpty ? "查看原帖了解详情" : event.summary) : event.quotation)
                            .font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Text(event.sourceName + " · " + event.status).font(.system(size: 10)).foregroundStyle(DashboardTheme.muted)
                            Spacer()
                            Link("查看原帖 ↗", destination: event.source).font(.system(size: 11)).foregroundStyle(DashboardTheme.pearl)
                        }
                    }
                }
            }.padding(14)
        }.frame(width: 330, height: min(300, CGFloat(events.reduce(0) { $0 + (max($1.quotation.count, $1.summary.count) > 180 ? 220 : 160) })))
            .background(DashboardTheme.card).foregroundStyle(Color(white: 0.94)).preferredColorScheme(.dark)
    }
}
