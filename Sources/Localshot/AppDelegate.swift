import AppKit
import Carbon
import Sparkle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let captureCoordinator = CaptureCoordinator()
    private var statusItem: NSStatusItem?
    private var globalHotKey: GlobalHotKey?
    private var preferencesController: PreferencesWindowController?
    private var updaterController: SPUStandardUpdaterController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        if Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil {
            updaterController = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: nil,
                userDriverDelegate: nil
            )
        }
        configureStatusItem()
        globalHotKey = GlobalHotKey(
            keyCode: UInt32(kVK_ANSI_9),
            modifiers: UInt32(cmdKey | shiftKey)
        ) { [weak self] in
            self?.captureCoordinator.startCapture()
        }

        if ProcessInfo.processInfo.arguments.contains("--capture-smoke-test") {
            captureCoordinator.onOverlayShown = {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    print("Localshot real capture overlay test passed")
                    NSApp.terminate(nil)
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.captureCoordinator.startCapture()
            }
        }
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "camera.viewfinder",
                accessibilityDescription: "Localshot"
            )
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        let capture = NSMenuItem(
            title: "Take Screenshot",
            action: #selector(takeScreenshot(_:)),
            keyEquivalent: "9"
        )
        capture.keyEquivalentModifierMask = [.command, .shift]
        capture.target = self
        menu.addItem(capture)
        menu.addItem(.separator())

        let preferences = NSMenuItem(
            title: "Preferences…",
            action: #selector(showPreferences(_:)),
            keyEquivalent: ","
        )
        preferences.keyEquivalentModifierMask = [.command]
        preferences.target = self
        menu.addItem(preferences)

        if let updaterController {
            let checkForUpdates = NSMenuItem(
                title: "Check for Updates…",
                action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                keyEquivalent: ""
            )
            checkForUpdates.target = updaterController
            menu.addItem(checkForUpdates)
        }

        let about = NSMenuItem(
            title: "About Localshot…",
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        )
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quit Localshot",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    @objc private func takeScreenshot(_ sender: Any?) {
        captureCoordinator.startCapture()
    }

    @objc private func showPreferences(_ sender: Any?) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController()
        }
        preferencesController?.showWindow(sender)
    }

    @objc private func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Localshot",
            .applicationIcon: NSApp.applicationIconImage as Any,
            .credits: NSAttributedString(
                string: "A fast, local-only screenshot and annotation utility for macOS."
            )
        ])
    }
}
