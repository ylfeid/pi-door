import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    let menu = NSMenu()
    private(set) var rowViews: [UUID: StatusRowView] = [:]
    private var menuOpen = false
    private var settingsWindow: NSWindow?
    private var iconState: Aggregate?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = MainMenu.make()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        model.onStatusChange = { [weak self] in self?.statusChanged() }
        updateIcon()
        model.start()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.pause() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                MainActor.assumeIsolated { self?.model.resume() }
            }
        }

        if model.configs.isEmpty { openSettings() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await model.shutdown()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func statusChanged() {
        updateIcon()
        if menuOpen { rebuildMenu() }
    }

    private func updateIcon() {
        let state = model.aggregate
        guard state != iconState, let button = statusItem.button else { return }
        iconState = state
        button.image = MenuBarIcon.image(slashed: state == .disabled)
        button.appearsDisabled = !(state == .enabled || state == .disabled)
        button.toolTip = switch state {
        case .enabled: "Pi-door: blocking active"
        case .disabled: "Pi-door: blocking inactive"
        case .error: "Pi-door: can't reach Pi-hole"
        case .unknown: "Pi-door: checking…"
        case .notConfigured: "Pi-door: not set up"
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        rebuildMenu()
        model.refreshAll(summary: true)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        if model.configs.isEmpty {
            menu.addItem(.label("No Pi-hole set up yet"))
            menu.addItem(.separator())
            menu.addItem(ActionItem("Set Up Pi-door…") { [weak self] in self?.openSettings() })
        } else {
            let multiple = model.configs.count > 1
            for (i, c) in model.configs.enumerated() {
                if i > 0 { menu.addItem(.separator()) }
                if multiple { menu.addItem(.sectionHeader(title: c.name)) }
                addInstance(c)
            }
        }

        menu.addItem(.separator())
        menu.addItem(ActionItem("Settings…", key: ",") { [weak self] in self?.openSettings() })
        menu.addItem(ActionItem("Quit", key: "q") { NSApp.terminate(nil) })

        let ids = Set(model.configs.map(\.id))
        rowViews = rowViews.filter { ids.contains($0.key) }
    }

    private func addInstance(_ c: PiholeConfig) {
        let s = model.statuses[c.id]

        let row = rowViews[c.id] ?? StatusRowView()
        rowViews[c.id] = row
        row.onToggle = { [weak self] on in
            guard let self else { return }
            let secs = model.offDuration
            model.setBlocking(on, seconds: on || secs == 0 ? nil : secs, ids: [c.id])
        }
        row.configure(s)
        let rowItem = NSMenuItem()
        rowItem.view = row
        menu.addItem(rowItem)

        let sum = s?.error == nil ? s?.summary : nil
        menu.addItem(.separator())
        menu.addItem(.stat("Total queries", sum.map { $0.queries.formatted() } ?? "—"))
        menu.addItem(.stat("Queries blocked", sum.map { $0.blocked.formatted() } ?? "—"))
        menu.addItem(.stat("Percentage blocked", sum.map { percent($0.percentBlocked) } ?? "—"))
        menu.addItem(.stat("Domains on blocklists", sum.map { $0.domainsOnList.formatted() } ?? "—"))

        let sys = s?.error == nil ? s?.system : nil
        menu.addItem(.separator())
        menu.addItem(.stat("CPU usage", sys?.cpuPercent.map(percent) ?? "—"))
        menu.addItem(.stat("Memory usage", sys?.memoryPercent.map(percent) ?? "—"))
        menu.addItem(.stat("Temperature", sys.flatMap(temperature) ?? "—"))
    }

    private func percent(_ v: Double) -> String {
        (v / 100).formatted(.percent.precision(.fractionLength(1)))
    }

    private func temperature(_ s: SystemInfo) -> String? {
        guard let t = s.temperature else { return nil }
        let value = t.formatted(.number.precision(.fractionLength(1)))
        return s.temperatureUnit == "K" ? "\(value) K" : "\(value) °\(s.temperatureUnit)"
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(model: model))
            let w = NSWindow(contentViewController: host)
            w.title = "Pi-door Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ note: Notification) {
        settingsWindow = nil
        NSApp.setActivationPolicy(.accessory)
    }
}

enum MainMenu {
    @MainActor static func make() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(withTitle: "About Pi-door", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Pi-door", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Pi-door", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu: app, title: "Pi-door")

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu: edit, title: "Edit")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu: window, title: "Window")
        return main
    }
}

private extension NSMenu {
    func addItem(submenu: NSMenu, title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        addItem(item)
    }
}
