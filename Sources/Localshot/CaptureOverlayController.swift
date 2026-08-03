import AppKit
import UniformTypeIdentifiers

@MainActor
final class CaptureSelectionGroup {
    private struct WeakOverlayView {
        weak var value: CaptureOverlayView?
    }

    /// Overlay views are owned by their panels. The group only coordinates
    /// between them, so it holds weak references — a strong array here would
    /// keep every capture's full-resolution image alive for the group's
    /// lifetime.
    private var views: [WeakOverlayView] = []
    private(set) weak var activeView: CaptureOverlayView?

    func register(_ view: CaptureOverlayView) {
        views.append(WeakOverlayView(value: view))
    }

    func selectionWillBegin(in activeView: CaptureOverlayView) {
        self.activeView = activeView
        views.removeAll { $0.value == nil }
        for view in views.compactMap(\.value) where view !== activeView {
            view.clearSelection()
        }
    }
}

@MainActor
final class CaptureOverlayController: NSObject, CaptureOverlayViewDelegate {
    var onClose: (() -> Void)?

    private struct Overlay {
        let panel: CapturePanel
        let view: CaptureOverlayView
        let screen: NSScreen
    }

    private let overlays: [Overlay]
    private let selectionGroup = CaptureSelectionGroup()
    private var sharingPicker: NSSharingServicePicker?

    var overlayScreenFrames: [CGRect] {
        overlays.map(\.screen.frame)
    }

    var visibleOverlayCount: Int {
        overlays.lazy.filter(\.panel.isVisible).count
    }

    init(captures: [DisplayCapture]) {
        overlays = captures.map { capture in
            let contentRect = CGRect(origin: .zero, size: capture.screen.frame.size)
            let view = CaptureOverlayView(frame: contentRect, capture: capture.image)
            let panel = CapturePanel(
                contentRect: capture.screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false,
                screen: capture.screen
            )
            return Overlay(panel: panel, view: view, screen: capture.screen)
        }
        super.init()

        for overlay in overlays {
            overlay.view.delegate = self
            selectionGroup.register(overlay.view)
            overlay.panel.contentView = overlay.view
            overlay.panel.isOpaque = true
            overlay.panel.backgroundColor = .black
            overlay.panel.level = .screenSaver
            overlay.panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            overlay.panel.hidesOnDeactivate = false
            overlay.panel.hasShadow = false
            overlay.panel.sharingType = .none
            overlay.panel.acceptsMouseMovedEvents = true
            overlay.panel.setFrame(overlay.screen.frame, display: false)
        }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        for overlay in overlays {
            overlay.panel.orderFrontRegardless()
        }

        let mouseLocation = NSEvent.mouseLocation
        let preferred = overlays.first(where: { $0.screen.frame.contains(mouseLocation) })
            ?? overlays.first
        preferred?.panel.makeKeyAndOrderFront(nil)
        preferred?.panel.makeFirstResponder(preferred?.view)
    }

    func overlayViewWillBeginSelection(_ view: CaptureOverlayView) {
        for overlay in overlays {
            overlay.panel.removeChildWindow(NSColorPanel.shared)
        }
        NSColorPanel.shared.orderOut(nil)
        selectionGroup.selectionWillBegin(in: view)
        panel(for: view)?.makeKeyAndOrderFront(nil)
    }

    func overlayViewDidCancel(_ view: CaptureOverlayView) {
        close()
    }

    func overlayView(_ view: CaptureOverlayView, perform action: CaptureOverlayView.OutputAction) {
        guard view.selection != nil,
              let image = view.renderedImage(downscaleRetina: LocalshotSettings.downscaleRetinaScreens) else {
            NSSound.beep()
            return
        }

        switch action {
        case .copy:
            copy(image)
            close()
        case .save:
            save(image, from: view)
        case .share:
            share(image, from: view)
        case .printImage:
            printImage(image, from: view)
        }
    }

    private func copy(_ image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    private func save(_ image: NSImage, from view: CaptureOverlayView) {
        guard let data = ImageRenderer.pngData(from: image) else {
            presentOutputError("The selected image could not be encoded as PNG.", preferred: view)
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let savePanel = NSSavePanel()
        savePanel.title = "Save Screenshot"
        savePanel.nameFieldStringValue = "Screenshot \(formatter.string(from: Date())).png"
        savePanel.allowedContentTypes = [.png]
        savePanel.canCreateDirectories = true

        hidePanels()
        NSApp.activate(ignoringOtherApps: true)
        let result = savePanel.runModal()
        if result == .OK, let url = savePanel.url {
            do {
                try data.write(to: url, options: .atomic)
                close()
            } catch {
                showAgain(preferred: view)
                presentOutputError(error.localizedDescription, preferred: view)
            }
        } else {
            showAgain(preferred: view)
        }
    }

    private func share(_ image: NSImage, from view: CaptureOverlayView) {
        guard let selection = view.selection else { return }
        let picker = NSSharingServicePicker(items: [image])
        picker.delegate = self
        sharingPicker = picker
        picker.show(relativeTo: selection, of: view, preferredEdge: .minY)
    }

    private func printImage(_ image: NSImage, from view: CaptureOverlayView) {
        let imageView = NSImageView(frame: CGRect(origin: .zero, size: image.size))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        let operation = NSPrintOperation(view: imageView)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true

        hidePanels()
        NSApp.activate(ignoringOtherApps: true)
        if operation.run() {
            close()
        } else {
            showAgain(preferred: view)
        }
    }

    private func hidePanels() {
        for overlay in overlays {
            overlay.panel.orderOut(nil)
        }
    }

    private func showAgain(preferred view: CaptureOverlayView) {
        for overlay in overlays {
            overlay.panel.orderFrontRegardless()
        }
        panel(for: view)?.makeKeyAndOrderFront(nil)
        panel(for: view)?.makeFirstResponder(view)
    }

    private func presentOutputError(_ message: String, preferred view: CaptureOverlayView) {
        hidePanels()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Localshot couldn’t finish that action"
        alert.informativeText = message
        alert.runModal()
        showAgain(preferred: view)
    }

    func close() {
        // The panels are freed when this controller is released — the
        // coordinator drops it in `onClose` below, and NSApp.windows does not
        // retain, so an ordered-out panel dies with its last reference. That
        // release happens after the current event has unwound, which is what
        // makes it safe: `close()` is usually reached from inside an overlay
        // view's own event handler, so tearing the view down synchronously
        // here would be a use-after-free.
        for overlay in overlays {
            overlay.view.prepareForRemoval()
            overlay.panel.removeChildWindow(NSColorPanel.shared)
            overlay.panel.orderOut(nil)
        }
        NSColorPanel.shared.orderOut(nil)
        NSCursor.arrow.set()
        sharingPicker?.delegate = nil
        sharingPicker = nil
        onClose?()
    }

    private func panel(for view: CaptureOverlayView) -> CapturePanel? {
        overlays.first(where: { $0.view === view })?.panel
    }
}

// `@preconcurrency` because NSSharingServicePickerDelegate is not annotated
// @MainActor in the SDK, so a main-actor method cannot satisfy it at compile
// time. AppKit delivers this callback on the main thread, so deferring the
// isolation check to run time is accurate rather than a workaround.
extension CaptureOverlayController: @preconcurrency NSSharingServicePickerDelegate {
    /// Sent when a service is chosen or the picker is dismissed. Without this
    /// the picker — and the rendered image it holds — is retained until the
    /// next share.
    func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        didChoose service: NSSharingService?
    ) {
        sharingServicePicker.delegate = nil
        if sharingPicker === sharingServicePicker {
            sharingPicker = nil
        }
    }
}

/// Internal rather than private so the multi-display self-test can assert that
/// no panel instance survives `close()`.
final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
