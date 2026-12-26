// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

@MainActor
final class PausePrompt: NSObject, NSTextFieldDelegate {
    let field = NSTextField(string: "15")
    let unit = NSPopUpButton()
    let pauseButton = NSButton(title: "Pause", target: nil, action: nil)
    let window = NSWindow(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)

    private static let units: [(title: String, seconds: Int)] = [("minutes", 60), ("hours", 3600)]

    override init() {
        super.init()
        let title = NSTextField(labelWithString: "Pause blocking for")
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)

        field.alignment = .right
        field.delegate = self
        field.setAccessibilityLabel("Pause length")
        unit.addItems(withTitles: Self.units.map(\.title))
        unit.setAccessibilityLabel("Unit")
        let length = NSStackView(views: [field, unit])
        length.distribution = .fill
        unit.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancelButton.keyEquivalent = "\u{1b}"
        pauseButton.target = self
        pauseButton.action = #selector(pause)
        pauseButton.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancelButton, pauseButton])
        buttons.distribution = .fillEqually

        let stack = NSStackView(views: [title, length, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(18, after: length)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.widthAnchor.constraint(equalToConstant: 200),
            length.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
            field.widthAnchor.constraint(equalToConstant: 64),
        ])

        window.title = "Pause blocking"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(b)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .modalPanel
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.initialFirstResponder = field
    }

    var seconds: Int? {
        guard let n = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), (1...999).contains(n) else { return nil }
        return n * Self.units[unit.indexOfSelectedItem].seconds
    }

    func controlTextDidChange(_ note: Notification) {
        pauseButton.isEnabled = seconds != nil
    }

    @objc private func pause() { NSApp.stopModal(withCode: .OK) }
    @objc private func cancel() { NSApp.stopModal(withCode: .cancel) }

    func run() -> Int? {
        NSApp.activate()
        window.center()
        defer { window.orderOut(nil) }
        return NSApp.runModal(for: window) == .OK ? seconds : nil
    }
}
