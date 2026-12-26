// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    let menu = NSMenu()
    private(set) var rowViews: [UUID: StatusRowView] = [:]
    private var pauseItems: [UUID: NSMenuItem] = [:]
    private var statItems: [UUID: [NSMenuItem]] = [:]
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
        if menuOpen { updateMenu() }
    }

    private func updateIcon() {
        let state = model.aggregate
        guard state != iconState, let button = statusItem.button else { return }
        iconState = state
        button.image = MenuBarIcon.image(slashed: state == .disabled)
        button.appearsDisabled = !(state == .enabled || state == .disabled)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        rebuildMenu()
        model.refreshAll(summary: true)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
    }

    private func updateMenu() {
        guard Set(statItems.keys) == Set(model.configs.map(\.id)) else { return rebuildMenu() }
        for c in model.configs {
            let s = model.statuses[c.id]
            rowViews[c.id]?.configure(s)
            if let pause = pauseItems[c.id], pause.isEnabled != canPause(s) { pause.isEnabled.toggle() }
            let rows = (statItems[c.id] ?? []).compactMap { $0.view as? StatRowView }
            for (row, stat) in zip(rows, stats(s)) where row.value != stat.1 { row.value = stat.1 }
            if rows.contains(where: { $0.neededWidth > $0.frame.width }),
               !pauseItems.values.contains(where: { $0 === menu.highlightedItem }) {
                return rebuildMenu()
            }
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        pauseItems = [:]
        statItems = [:]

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

        let pause = NSMenuItem(title: "Disable blocking", action: nil, keyEquivalent: "")
        pause.submenu = pauseMenu(for: c.id)
        pause.isEnabled = canPause(s)
        pauseItems[c.id] = pause
        menu.addItem(pause)

        let items = stats(s).map { NSMenuItem.stat($0.0, $0.1) }
        statItems[c.id] = items
        menu.addItem(.separator())
        items.prefix(4).forEach(menu.addItem)
        menu.addItem(.separator())
        items.dropFirst(4).forEach(menu.addItem)
    }

    private func stats(_ s: InstanceStatus?) -> [(String, String)] {
        let sum = s?.error == nil ? s?.summary : nil
        let sys = s?.error == nil ? s?.system : nil
        return [
            ("Total queries", sum.map { $0.queries.formatted() } ?? "—"),
            ("Queries blocked", sum.map { $0.blocked.formatted() } ?? "—"),
            ("Percentage blocked", sum.map { percent($0.percentBlocked) } ?? "—"),
            ("Domains on blocklists", sum.map { $0.domainsOnList.formatted() } ?? "—"),
            ("CPU usage", sys?.cpuPercent.map(percent) ?? "—"),
            ("Memory usage", sys?.memoryPercent.map(percent) ?? "—"),
            ("Temperature", sys.flatMap(temperature) ?? "—"),
        ]
    }

    private func canPause(_ s: InstanceStatus?) -> Bool {
        guard let s, s.error == nil else { return false }
        switch s.blocking {
        case .enabled, .disabled: return true
        default: return false
        }
    }

    private func pauseMenu(for id: UUID) -> NSMenu {
        let sub = NSMenu()
        sub.autoenablesItems = false
        for (title, minutes) in [("5 minutes", 5), ("15 minutes", 15), ("30 minutes", 30), ("1 hour", 60)] {
            sub.addItem(ActionItem(title) { [weak self] in
                self?.model.setBlocking(false, seconds: minutes * 60, ids: [id])
            })
        }
        sub.addItem(.separator())
        sub.addItem(ActionItem("Custom…") { [weak self] in
            guard let secs = PausePrompt().run() else { return }
            self?.model.setBlocking(false, seconds: secs, ids: [id])
        })
        return sub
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
