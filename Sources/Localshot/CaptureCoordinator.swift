import AppKit
@preconcurrency import ScreenCaptureKit

struct DisplayCapture {
    let image: CGImage
    let screen: NSScreen
}

@MainActor
final class CaptureCoordinator {
    var onOverlayShown: (() -> Void)?

    private var overlayController: CaptureOverlayController?
    private var isCapturing = false

    func startCapture() {
        guard !isCapturing else { return }

        // Reclaim any previous overlay instead of bailing out. If a controller
        // is ever left behind, bailing would pin its captures for the rest of
        // the session and silently disable the hot key.
        if let existing = overlayController {
            existing.close()
            overlayController = nil
        }
        isCapturing = true

        Task { @MainActor in
            do {
                let captures = try await captureAllDisplays()
                let controller = CaptureOverlayController(captures: captures)
                controller.onClose = { [weak self] in
                    self?.overlayController = nil
                }
                overlayController = controller
                controller.show()
                onOverlayShown?()
            } catch {
                presentCaptureError(error)
            }
            isCapturing = false
        }
    }

    private func captureAllDisplays() async throws -> [DisplayCapture] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            throw CaptureError.noDisplay
        }

        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        let ownBundleID = Bundle.main.bundleIdentifier
        let excludedApplications = content.applications.filter {
            $0.bundleIdentifier == ownBundleID
        }
        var captures: [DisplayCapture] = []
        captures.reserveCapacity(screens.count)

        for screen in screens {
            guard let screenNumber = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber else {
                throw CaptureError.noDisplay
            }
            let displayID = CGDirectDisplayID(screenNumber.uint32Value)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw CaptureError.noDisplay
            }

            let filter = SCContentFilter(
                display: display,
                excludingApplications: excludedApplications,
                exceptingWindows: []
            )
            let configuration = SCStreamConfiguration()
            configuration.width = Int(screen.frame.width * screen.backingScaleFactor)
            configuration.height = Int(screen.frame.height * screen.backingScaleFactor)
            configuration.showsCursor = false
            configuration.captureResolution = .best

            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            captures.append(DisplayCapture(image: image, screen: screen))
        }
        return captures
    }

    private func presentCaptureError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Localshot couldn’t capture the screen"
        alert.informativeText = "Allow Localshot in System Settings → Privacy & Security → Screen & System Audio Recording, then try again.\n\n\(error.localizedDescription)"
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private enum CaptureError: LocalizedError {
        case noDisplay

        var errorDescription: String? {
            "One or more attached displays could not be captured."
        }
    }
}
