// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

enum MenuBarIcon {
    private static let logo: NSImage? = Bundle.main.url(forResource: "pihole-logo", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    static func image(slashed: Bool) -> NSImage {
        guard let logo else {
            return NSImage(systemSymbolName: slashed ? "shield.slash" : "shield", accessibilityDescription: "Pi-door")!
        }
        let h: CGFloat = 17
        let w = (h * logo.size.width / logo.size.height).rounded(.up)
        let canvas = NSSize(width: slashed ? max(w, 15) : w, height: h)
        let img = NSImage(size: canvas, flipped: false) { r in
            let logoRect = NSRect(x: (r.width - w) / 2, y: 0, width: w, height: h)
            let alpha: CGFloat = slashed ? 0.6 : 1
            logo.draw(in: logoRect, from: .zero, operation: .sourceOver, fraction: alpha)
            if slashed {
                let ctx = NSGraphicsContext.current!
                let line = NSBezierPath()
                line.move(to: NSPoint(x: 0.5, y: h - 0.5))
                line.line(to: NSPoint(x: r.width - 0.5, y: 0.5))
                line.lineCapStyle = .round
                ctx.compositingOperation = .destinationOut
                line.lineWidth = 3.2
                line.stroke()
                ctx.compositingOperation = .sourceOver
                NSColor.black.withAlphaComponent(alpha).set()
                line.lineWidth = 1.3
                line.stroke()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = slashed ? "Pi-door: blocking off" : "Pi-door"
        return img
    }
}

final class StatusRowView: NSView {
    var onToggle: ((Bool) -> Void)?

    private let dot = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let toggle = NSSwitch()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 210, height: 32))
        autoresizingMask = [.width]

        title.font = .menuFont(ofSize: 0)
        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(toggled)
        toggle.setAccessibilityLabel("Blocking")

        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1

        for v in [dot, text, toggle] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: StatRowView.inset),
            dot.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 9),
            dot.heightAnchor.constraint(equalToConstant: 9),
            text.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 7),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -10),
            toggle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -StatRowView.inset),
            toggle.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func toggled() { onToggle?(toggle.state == .on) }

    func configure(_ s: InstanceStatus?) {
        let color: NSColor
        var detailText: String?
        if let err = s?.error {
            color = .systemRed
            title.stringValue = "Status: unreachable"
            detailText = err
            toggle.state = .off
            toggle.isEnabled = false
        } else {
            switch s?.blocking {
            case .enabled:
                color = .systemGreen
                title.stringValue = "Status: active"
                toggle.state = .on
                toggle.isEnabled = true
            case .disabled(let until):
                color = .systemRed
                title.stringValue = "Status: inactive"
                detailText = until.map {
                    let sameDay = Calendar.current.isDateInToday($0)
                    return "Back on at \($0.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened))"
                }
                toggle.state = .off
                toggle.isEnabled = true
            case .unknown:
                color = .systemGray
                title.stringValue = "Status: unknown"
                toggle.isEnabled = false
            case nil:
                color = .systemGray
                title.stringValue = "Status: checking…"
                toggle.isEnabled = false
            }
        }
        dot.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .regular).applying(.init(paletteColors: [color])))
        detail.stringValue = detailText ?? ""
        detail.isHidden = detailText == nil
        setFrameSize(NSSize(width: frame.width, height: detailText == nil ? 32 : 44))
    }

    var switchControl: NSSwitch { toggle }
    var titleText: String { title.stringValue + (detail.isHidden ? "" : " — " + detail.stringValue) }
}

final class StatRowView: NSView {
    static let inset: CGFloat = 12

    let label: String
    var value: String { didSet { showValue() } }
    private let labelField: NSTextField
    private let valueField = NSTextField(labelWithString: "")

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
        labelField = NSTextField(labelWithString: label)
        let l = labelField, v = valueField
        let font = NSFont.menuFont(ofSize: 0)
        l.font = font
        l.textColor = .labelColor
        v.font = .monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular)
        v.textColor = .labelColor
        v.alignment = .right
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: 22))
        showValue()
        setFrameSize(NSSize(width: neededWidth, height: 22))
        autoresizingMask = [.width]
        for f in [l, v] {
            f.translatesAutoresizingMaskIntoConstraints = false
            addSubview(f)
        }
        NSLayoutConstraint.activate([
            l.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            l.centerYAnchor.constraint(equalTo: centerYAnchor),
            v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            v.centerYAnchor.constraint(equalTo: centerYAnchor),
            v.leadingAnchor.constraint(greaterThanOrEqualTo: l.trailingAnchor, constant: 16),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    private func showValue() {
        valueField.stringValue = value
        setAccessibilityLabel("\(label): \(value)")
    }

    var neededWidth: CGFloat {
        let valueWidth = value == "—"
            ? (1_000_000.formatted() as NSString).size(withAttributes: [.font: valueField.font!]).width.rounded(.up)
            : valueField.fittingSize.width
        return Self.inset + labelField.fittingSize.width + 24 + valueWidth + Self.inset
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}

extension NSMenuItem {
    static func stat(_ label: String, _ value: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.view = StatRowView(label, value)
        return item
    }

    static func label(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
