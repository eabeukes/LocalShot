import AppKit

@MainActor
final class PreferencesWindowController: NSWindowController {
    private let downscaleCheckbox: NSButton

    init() {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 610, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Localshot Preferences"
        window.isReleasedWhenClosed = false
        window.center()

        downscaleCheckbox = NSButton(
            checkboxWithTitle: "Downscale Retina screens",
            target: nil,
            action: nil
        )
        super.init(window: window)

        buildContent(in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        downscaleCheckbox.state = LocalshotSettings.downscaleRetinaScreens ? .on : .off
        NSApp.activate(ignoringOtherApps: true)
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }

    private func buildContent(in window: NSWindow) {
        guard let content = window.contentView else { return }

        let captureLabel = label("Capture screenshot:")
        captureLabel.frame = CGRect(x: 32, y: 112, width: 235, height: 30)
        content.addSubview(captureLabel)

        let shortcut = ShortcutDisplayView(frame: CGRect(x: 300, y: 110, width: 274, height: 36))
        content.addSubview(shortcut)

        downscaleCheckbox.target = self
        downscaleCheckbox.action = #selector(toggleDownscale(_:))
        downscaleCheckbox.font = .systemFont(ofSize: 21)
        downscaleCheckbox.frame = CGRect(x: 28, y: 58, width: 360, height: 32)
        downscaleCheckbox.state = LocalshotSettings.downscaleRetinaScreens ? .on : .off
        content.addSubview(downscaleCheckbox)

        let note = label("Higher-resolution captures are kept by default.", size: 12, color: .secondaryLabelColor)
        note.frame = CGRect(x: 33, y: 28, width: 350, height: 18)
        content.addSubview(note)
    }

    private func label(_ value: String, size: CGFloat = 22, color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: value)
        field.font = .systemFont(ofSize: size)
        field.textColor = color
        return field
    }

    @objc private func toggleDownscale(_ sender: NSButton) {
        LocalshotSettings.downscaleRetinaScreens = sender.state == .on
    }
}

private final class ShortcutDisplayView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.controlBackgroundColor.setFill()
        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        background.fill()
        NSColor.separatorColor.setStroke()
        background.lineWidth = 1
        background.stroke()

        let shortcut = "⇧⌘9"
        let attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.labelColor,
            .font: NSFont.systemFont(ofSize: 20, weight: .medium)
        ]
        let size = shortcut.size(withAttributes: attributes)
        shortcut.draw(
            at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
            withAttributes: attributes
        )
    }
}
