// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS " : "FAIL ") + name)
    if !ok { failures += 1 }
}
func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

func lines(_ menu: NSMenu) -> [String] {
    menu.items.map { i in
        if i.isSeparatorItem { return "────" }
        if let row = i.view as? StatusRowView {
            return "● \(row.titleText)   [switch \(row.switchControl.state == .on ? "ON" : "off")\(row.switchControl.isEnabled ? "" : ", disabled")]"
        }
        if let stat = i.view as? StatRowView { return "\(stat.label)  …  \(stat.value)" }
        return i.title
    }
}

@MainActor func clientTests() async {
    var v6 = PiholeConfig(); v6.address = "127.0.0.1:8053/admin/"
    do {
        _ = try await PiholeClient(config: v6, password: "nope").blocking()
        check("v6 wrong password rejected", false)
    } catch {
        check("v6 wrong password -> \(error.localizedDescription)", { if case .unauthorized = error as? PiholeError { true } else { false } }())
    }
    do {
        let c = try PiholeClient(config: v6, password: "test")
        check("v6 blocking enabled", try await c.blocking() == .enabled)
        let (s, sys) = try await c.details()
        check("v6 stats", s == Summary(queries: 48213, blocked: 6120, percentBlocked: 12.69, domainsOnList: 181245))
        check("v6 CPU = 34% over 4 cores = 8.5%", sys?.cpuPercent == 8.5)
        check("v6 memory 41.27%", sys?.memoryPercent == 41.27)
        check("v6 temperature 47.85 C", sys?.temperature == 47.85 && sys?.temperatureUnit == "C")
        if case .disabled(let u?) = try await c.setBlocking(false, seconds: 3) {
            check("v6 off with timer", u.timeIntervalSinceNow > 1)
        } else { check("v6 off with timer", false) }
        await sleep(3.5)
        check("v6 back on after timer", try await c.blocking() == .enabled)
        _ = try await c.setBlocking(false, seconds: nil)
        check("v6 off until switched on", try await c.blocking() == .disabled(until: nil))
        check("v6 on", try await c.setBlocking(true, seconds: nil) == .enabled)
        await c.logout(); c.close()
    } catch { check("v6 flow: \(error)", false) }

    var v5 = PiholeConfig(); v5.address = "http://127.0.0.1:8054"; v5.apiVersion = .v5
    do {
        let c = try PiholeClient(config: v5, password: "tok5")
        check("v5 blocking", try await c.blocking() == .enabled)
        let (s, sys) = try await c.details()
        check("v5 stats, no system info", s.queries == 900 && sys == nil)
        if case .disabled(let u?) = try await c.setBlocking(false, seconds: 60) {
            check("v5 off with timer", u.timeIntervalSinceNow > 50)
        } else { check("v5 off with timer", false) }
        if case .disabled(let u?) = try await c.blocking() {
            check("v5 keeps the end time on the next poll", u.timeIntervalSinceNow > 50)
        } else { check("v5 keeps the end time on the next poll", false) }
        check("v5 on", try await c.setBlocking(true, seconds: nil) == .enabled)
        do { _ = try await PiholeClient(config: v5, password: "x").blocking(); check("v5 bad token", false) }
        catch { check("v5 bad token -> \(error.localizedDescription)", true) }
    } catch { check("v5 flow: \(error)", false) }

    var dead = PiholeConfig(); dead.address = "127.0.0.1:1"
    do { _ = try await PiholeClient(config: dead, password: "").blocking() } catch { print("     unreachable -> \(error.localizedDescription)") }
}

@MainActor func renderView(_ view: NSView, size: NSSize, to path: String, dark: Bool = false) {
    let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    win.contentView = view
    win.orderFront(nil)
    view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    win.orderOut(nil)
}

@MainActor func renderMenuMock(_ d: AppDelegate, to path: String) {
    let width = d.menu.items.compactMap { $0.view?.frame.width }.max() ?? 250
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 0
    stack.edgeInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)

    let icons = NSStackView(views: [false, true].map { NSImageView(image: MenuBarIcon.image(slashed: $0)) })
    icons.spacing = 16
    icons.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 8, right: 0)
    stack.addArrangedSubview(icons)

    for item in d.menu.items {
        if let stat = item.view as? StatRowView {
            let v = StatRowView(stat.label, stat.value)
            v.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([v.widthAnchor.constraint(equalToConstant: width),
                                         v.heightAnchor.constraint(equalToConstant: 22)])
            stack.addArrangedSubview(v)
        } else if let v = item.view {
            let h = v.frame.height
            let active = (v as? StatusRowView)?.titleText.hasPrefix("Status: active") == true
            let fresh = StatusRowView()
            fresh.configure(InstanceStatus(blocking: active ? .enabled : .disabled(until: nil)))
            let v = fresh
            v.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([v.widthAnchor.constraint(equalToConstant: width),
                                         v.heightAnchor.constraint(equalToConstant: h)])
            stack.addArrangedSubview(v)
        } else if item.isSeparatorItem {
            let box = NSBox(); box.boxType = .separator
            box.translatesAutoresizingMaskIntoConstraints = false
            let wrap = NSView(); wrap.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(box)
            NSLayoutConstraint.activate([
                wrap.widthAnchor.constraint(equalToConstant: width), wrap.heightAnchor.constraint(equalToConstant: 11),
                box.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14),
                box.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                box.centerYAnchor.constraint(equalTo: wrap.centerYAnchor)])
            stack.addArrangedSubview(wrap)
        } else {
            let t = NSTextField(labelWithAttributedString: item.attributedTitle ?? NSAttributedString(string: item.title, attributes: [.font: NSFont.menuFont(ofSize: 0)]))
            let wrap = NSView(); wrap.translatesAutoresizingMaskIntoConstraints = false
            t.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(t)
            NSLayoutConstraint.activate([
                wrap.widthAnchor.constraint(equalToConstant: width), wrap.heightAnchor.constraint(equalToConstant: 22),
                t.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14),
                t.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                t.centerYAnchor.constraint(equalTo: wrap.centerYAnchor)])
            stack.addArrangedSubview(wrap)
        }
    }
    let size = stack.fittingSize
    stack.frame = NSRect(origin: .zero, size: size)
    let bg = NSVisualEffectView(frame: stack.frame)
    bg.material = .menu
    bg.state = .active
    bg.addSubview(stack)
    renderView(bg, size: size, to: path)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let cfg = [PiholeConfig(id: UUID(), name: "Living room", address: "127.0.0.1:8054")]
    UserDefaults.standard.set(try! JSONEncoder().encode(cfg), forKey: "configs")
    UserDefaults.standard.set(0, forKey: "offDuration")
    let out = CommandLine.arguments[1]

    Task { @MainActor in
        print("== Client"); await clientTests()

        print("\n== Menu")
        let d = AppDelegate()
        d.applicationDidFinishLaunching(Notification(name: .init("x")))
        await sleep(1)
        d.menuWillOpen(d.menu); await sleep(1)
        let menu1 = lines(d.menu)
        menu1.forEach { print("     " + $0) }
        let labels = menu1.map { $0.components(separatedBy: "  …  ")[0] }
        check("menu order", labels[0].hasPrefix("● Status: active") && Array(labels.dropFirst()) == [
            "Disable blocking",
            "────", "Total queries", "Queries blocked", "Percentage blocked", "Domains on blocklists",
            "────", "CPU usage", "Memory usage", "Temperature",
            "────", "Settings…", "Quit"])
        check("temperature from sensor list fallback", menu1.contains { $0.hasPrefix("Temperature") && $0.contains("52") })
        renderMenuMock(d, to: out + "/menu-active.png")

        d.menuWillOpen(d.menu); await sleep(0.5)
        let row = d.rowViews.values.first!
        row.switchControl.state = .off
        row.switchControl.sendAction(row.switchControl.action, to: row.switchControl.target)
        await sleep(1)
        let menu2 = lines(d.menu)
        check("switch off -> \(menu2[0])", menu2[0].hasPrefix("● Status: inactive") && menu2[0].contains("switch off"))
        renderMenuMock(d, to: out + "/menu-inactive.png")

        d.menuWillOpen(d.menu); await sleep(0.5)
        row.switchControl.state = .on
        row.switchControl.sendAction(row.switchControl.action, to: row.switchControl.target)
        await sleep(1)
        check("switch on -> \(lines(d.menu)[0])", lines(d.menu)[0].hasPrefix("● Status: active"))

        func pauseItem() -> NSMenuItem { d.menu.items.first { $0.title == "Disable blocking" }! }
        check("pause choices", pauseItem().submenu!.items.map(\.title) == ["5 minutes", "15 minutes", "30 minutes", "1 hour", "", "Custom…"])
        let before = pauseItem(), itemsBefore = d.menu.items
        before.submenu!.performActionForItem(at: 1)
        await sleep(1)
        check("pause 15 minutes -> \(lines(d.menu)[0])", lines(d.menu)[0].hasPrefix("● Status: inactive — Back on at"))
        let probe = try! PiholeClient(config: cfg[0], password: "")
        func remaining() async -> TimeInterval {
            if case .disabled(let u?) = try? await probe.blocking() { return u.timeIntervalSinceNow }
            return -1
        }
        var left = await remaining()
        check("server timer is 15 minutes", (880...900).contains(left))
        check("menu updated in place, so an open submenu stays open", pauseItem() === before && d.menu.items == itemsBefore)
        pauseItem().submenu!.performActionForItem(at: 3)
        await sleep(1)
        left = await remaining()
        check("pausing again replaces the timer (1 hour)", (3580...3600).contains(left))

        let p = PausePrompt()
        check("custom: default 15 minutes", p.seconds == 900)
        p.field.stringValue = "2"; p.unit.selectItem(at: 1)
        check("custom: 2 hours", p.seconds == 7200)
        for bad in ["", "0", "-5", "abc", "1.5", "1000"] {
            p.field.stringValue = bad
            p.controlTextDidChange(Notification(name: .init("x")))
            check("custom: rejects '\(bad)'", p.seconds == nil && !p.pauseButton.isEnabled)
        }
        p.field.stringValue = "45"; p.unit.selectItem(at: 0)
        p.controlTextDidChange(Notification(name: .init("x")))
        check("custom: 45 minutes, button on again", p.seconds == 2700 && p.pauseButton.isEnabled)

        let cancelled = PausePrompt()
        RunLoop.main.add(Timer(timeInterval: 0.3, repeats: false) { _ in
            MainActor.assumeIsolated {
                let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: cancelled.window.windowNumber,
                                           context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
                check("custom: Esc cancels", cancelled.window.performKeyEquivalent(with: esc))
            }
        }, forMode: .common)
        check("custom: cancelling pauses nothing", cancelled.run() == nil && !cancelled.window.isVisible)

        let press = Timer(timeInterval: 0.7, repeats: false) { _ in
            MainActor.assumeIsolated {
                guard let content = NSApp.modalWindow?.contentView else { return check("custom dialog opens", false) }
                func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
                content.cacheDisplay(in: content.bounds, to: rep)
                try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/custom.png"))
                all(content).compactMap { $0 as? NSTextField }.first { $0.isEditable }!.stringValue = "7"
                all(content).compactMap { $0 as? NSButton }.first { $0.title == "Pause" }!.performClick(nil)
            }
        }
        RunLoop.main.add(press, forMode: .common)
        pauseItem().submenu!.performActionForItem(at: 5)
        await sleep(1)
        left = await remaining()
        check("custom 7 minutes reaches the server", (400...420).contains(left))
        d.menuDidClose(d.menu)

        renderView(NSHostingView(rootView: SettingsView(model: AppModel())), size: NSSize(width: 640, height: 430), to: out + "/settings.png")
        for (name, slashed) in [("icon-active", false), ("icon-inactive", true)] {
            let img = MenuBarIcon.image(slashed: slashed)
            let v = NSImageView(frame: NSRect(x: 8, y: 8, width: img.size.width * 6, height: img.size.height * 6))
            img.size = NSSize(width: img.size.width * 6, height: img.size.height * 6)
            v.image = img; v.imageScaling = .scaleProportionallyUpOrDown
            let c = NSView(frame: NSRect(x: 0, y: 0, width: v.frame.width + 16, height: v.frame.height + 16)); c.addSubview(v)
            renderView(c, size: c.frame.size, to: out + "/\(name).png")
        }
        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
    app.run()
}
