import AppKit
import Darwin

if ProcessInfo.processInfo.arguments.contains("--multi-overlay-smoke-test") {
    _ = NSApplication.shared
    exit(SelfTests.runMultiDisplayOverlayLifecycle() ? 0 : 1)
} else if ProcessInfo.processInfo.arguments.contains("--overlay-smoke-test") {
    _ = NSApplication.shared
    exit(SelfTests.runOverlayLifecycle() ? 0 : 1)
} else if ProcessInfo.processInfo.arguments.contains("--self-test") {
    _ = NSApplication.shared
    exit(SelfTests.run() ? 0 : 1)
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
