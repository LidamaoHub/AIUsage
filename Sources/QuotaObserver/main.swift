import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var setupWindow: NSWindow?
    private var model: AppModel!
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model = AppModel()
        model.startNotices()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: "额度观察")
            button.toolTip = "额度观察 · Codex 与 Antigravity"
            button.target = self; button.action = #selector(togglePanel)
        }
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: PanelView(model: model, showSetup: { [weak self] in self?.openSetup() }))
        if !model.welcomed { openSetup() }
    }
    @objc private func togglePanel() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }
    private func openSetup() {
        popover.performClose(nil)
        if setupWindow == nil {
            let height = min(720, (NSScreen.main?.visibleFrame.height ?? 800) - 50)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: height), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "额度观察 · 连接与设置"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SetupPanelView(model: model, expanded: true, contentHeight: height, showSetup: { [weak self] in self?.openSetup() }))
            window.center(); setupWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }
    func applicationWillTerminate(_ notification: Notification) { model.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
