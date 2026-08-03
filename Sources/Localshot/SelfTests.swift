import AppKit

enum SelfTests {
    static func run() -> Bool {
        var failures: [String] = []
        checkSelectionGeometry(failures: &failures)
        checkToolbarLayout(failures: &failures)
        checkRendererOrientationAndScale(failures: &failures)
        checkAsymmetricRendererOrientation(failures: &failures)

        if failures.isEmpty {
            print("Localshot self-tests passed")
            return true
        }
        for failure in failures {
            fputs("FAIL: \(failure)\n", stderr)
        }
        return false
    }

    @MainActor
    static func runOverlayLifecycle() -> Bool {
        guard let capture = solidImage(width: 1_024, height: 768) else {
            fputs("FAIL: overlay smoke-test image creation\n", stderr)
            return false
        }

        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 1_024, height: 768),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        let view = CaptureOverlayView(frame: panel.contentView?.bounds ?? .zero, capture: capture)
        panel.contentView = view
        panel.makeKeyAndOrderFront(nil)
        panel.displayIfNeeded()

        guard let mouseDown = mouseEvent(
            type: .leftMouseDown,
            location: CGPoint(x: 160, y: 600),
            windowNumber: panel.windowNumber
        ), let mouseDragged = mouseEvent(
            type: .leftMouseDragged,
            location: CGPoint(x: 760, y: 160),
            windowNumber: panel.windowNumber
        ), let mouseUp = mouseEvent(
            type: .leftMouseUp,
            location: CGPoint(x: 760, y: 160),
            windowNumber: panel.windowNumber
        ) else {
            fputs("FAIL: overlay smoke-test mouse events\n", stderr)
            return false
        }
        view.mouseDown(with: mouseDown)
        view.mouseDragged(with: mouseDragged)
        view.mouseUp(with: mouseUp)
        view.display()

        guard let selection = view.selection else {
            fputs("FAIL: overlay smoke-test selection\n", stderr)
            return false
        }
        let toolbarLayout = CaptureToolbarLayout.calculate(
            selection: selection,
            bounds: view.bounds,
            verticalSize: CGSize(width: 42, height: 378),
            horizontalSize: CGSize(width: 210, height: 42),
            gap: 6,
            margin: 6
        )
        let pencilPoint = CGPoint(
            x: toolbarLayout.vertical.midX,
            y: view.bounds.maxY - toolbarLayout.vertical.minY - 21
        )
        guard let pencilClick = mouseEvent(
            type: .leftMouseDown,
            location: pencilPoint,
            windowNumber: panel.windowNumber
        ) else {
            fputs("FAIL: overlay smoke-test toolbar event\n", stderr)
            return false
        }
        view.mouseDown(with: pencilClick)
        if view.selection != selection {
            fputs("FAIL: overlay smoke-test toolbar hit testing\n", stderr)
            return false
        }
        view.display()

        if let snapshotPath = ProcessInfo.processInfo.environment["LOCALSHOT_TOOLBAR_SNAPSHOT"],
           let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                fputs("FAIL: overlay smoke-test snapshot rendering\n", stderr)
                return false
            }
            do {
                try data.write(to: URL(fileURLWithPath: snapshotPath))
            } catch {
                fputs("FAIL: overlay smoke-test snapshot write: \(error)\n", stderr)
                return false
            }
        }

        let secondView = CaptureOverlayView(frame: view.bounds, capture: capture)
        let selectionGroup = CaptureSelectionGroup()
        selectionGroup.register(view)
        selectionGroup.register(secondView)
        selectionGroup.selectionWillBegin(in: secondView)
        if view.selection != nil || selectionGroup.activeView !== secondView {
            fputs("FAIL: multi-display active selection handoff\n", stderr)
            return false
        }

        let deadline = Date(timeIntervalSinceNow: 0.25)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: deadline)
        }

        panel.orderOut(nil)
        print("Localshot overlay lifecycle test passed")
        return true
    }

    @MainActor
    static func runMultiDisplayOverlayLifecycle() -> Bool {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            fputs("FAIL: multi-display smoke-test screens\n", stderr)
            return false
        }

        var captures: [DisplayCapture] = []
        for screen in screens {
            guard let image = solidImage(
                width: max(1, Int(screen.frame.width.rounded())),
                height: max(1, Int(screen.frame.height.rounded()))
            ) else {
                fputs("FAIL: multi-display smoke-test image creation\n", stderr)
                return false
            }
            captures.append(DisplayCapture(image: image, screen: screen))
        }

        var succeeded = false
        var trackedCount = 0
        let trackedPanels = NSHashTable<CapturePanel>.weakObjects()
        // Nothing drains the top-level autorelease pool here, because this
        // harness never calls NSApplication.run(). The real app drains one per
        // event cycle; this pool stands in for that so the panels are released
        // deterministically before the check below.
        autoreleasepool {
            let controller = CaptureOverlayController(captures: captures)
            controller.show()
            let deadline = Date(timeIntervalSinceNow: 0.25)
            while Date() < deadline {
                RunLoop.current.run(mode: .default, before: deadline)
            }

            succeeded = controller.overlayScreenFrames == screens.map(\.frame)
                && controller.visibleOverlayCount == screens.count
            for window in NSApp.windows {
                if let panel = window as? CapturePanel {
                    trackedPanels.add(panel)
                }
            }
            trackedCount = trackedPanels.allObjects.count
            controller.close()

            // The panels go when the controller is released at the end of this
            // pool, so let the run loop settle first.
            let teardownDeadline = Date(timeIntervalSinceNow: 0.25)
            while Date() < teardownDeadline {
                RunLoop.current.run(mode: .default, before: teardownDeadline)
            }
        }
        if !succeeded {
            fputs("FAIL: multi-display overlay coverage\n", stderr)
            return false
        }
        // Guard against a vacuous pass: if nothing was tracked, the check below
        // proves nothing.
        if trackedCount != screens.count {
            fputs("FAIL: tracked \(trackedCount) panels, expected \(screens.count)\n", stderr)
            return false
        }
        // Every overlay panel — and with it the capture image its content view
        // holds — must be deallocated once the controller goes away. Weak
        // tracking is what gives this teeth: it catches a retain cycle, such as
        // a strong delegate reference, which a check on window visibility or
        // window count would sail straight past.
        let survivors = trackedPanels.allObjects.count
        if survivors > 0 {
            fputs("FAIL: \(survivors) overlay panel(s) not deallocated after close\n", stderr)
            return false
        }

        print("Localshot multi-display overlay test passed (\(screens.count) displays)")
        return true
    }

    private static func mouseEvent(
        type: NSEvent.EventType,
        location: CGPoint,
        windowNumber: Int
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )
    }

    private static func checkSelectionGeometry(failures: inout [String]) {
        let original = CGRect(x: 100, y: 100, width: 200, height: 150)
        let resized = SelectionHandle.topLeft.resized(
            rect: original,
            by: CGPoint(x: 20, y: 30)
        )
        if resized != CGRect(x: 120, y: 130, width: 180, height: 120) {
            failures.append("top-left resize geometry")
        }

        let minimum = SelectionHandle.left.resized(
            rect: CGRect(x: 0, y: 0, width: 100, height: 100),
            by: CGPoint(x: 99, y: 0),
            minimumSize: 16
        )
        if minimum != CGRect(x: 84, y: 0, width: 16, height: 100) {
            failures.append("minimum resize size")
        }
    }

    private static func checkToolbarLayout(failures: inout [String]) {
        let bounds = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let verticalSize = CGSize(width: 42, height: 378)
        let horizontalSize = CGSize(width: 210, height: 42)

        let right = CaptureToolbarLayout.calculate(
            selection: CGRect(x: 300, y: 300, width: 500, height: 300),
            bounds: bounds,
            verticalSize: verticalSize,
            horizontalSize: horizontalSize,
            gap: 6,
            margin: 6
        )
        if right.anchor != .lowerRight
            || right.vertical != CGRect(x: 806, y: 222, width: 42, height: 378)
            || right.horizontal != CGRect(x: 590, y: 606, width: 210, height: 42) {
            failures.append("lower-right toolbar anchor")
        }

        let left = CaptureToolbarLayout.calculate(
            selection: CGRect(x: 1_200, y: 300, width: 230, height: 300),
            bounds: bounds,
            verticalSize: verticalSize,
            horizontalSize: horizontalSize,
            gap: 6,
            margin: 6
        )
        if left.anchor != .lowerLeft
            || left.vertical != CGRect(x: 1_152, y: 222, width: 42, height: 378)
            || left.horizontal != CGRect(x: 1_200, y: 606, width: 210, height: 42) {
            failures.append("lower-left toolbar fallback")
        }

        let above = CaptureToolbarLayout.calculate(
            selection: CGRect(x: 300, y: 830, width: 500, height: 60),
            bounds: bounds,
            verticalSize: verticalSize,
            horizontalSize: horizontalSize,
            gap: 6,
            margin: 6
        )
        if above.anchor != .lowerRight || above.horizontal.minY != 782 {
            failures.append("toolbar fallback above selection")
        }

        let inside = CaptureToolbarLayout.calculate(
            selection: bounds,
            bounds: bounds,
            verticalSize: verticalSize,
            horizontalSize: horizontalSize,
            gap: 6,
            margin: 6
        )
        if inside.anchor != .insideRight
            || inside.vertical.intersects(inside.horizontal)
            || !bounds.contains(inside.vertical)
            || !bounds.contains(inside.horizontal) {
            failures.append("non-overlapping full-screen toolbar fallback")
        }
    }

    private static func checkRendererOrientationAndScale(failures: inout [String]) {
        guard let source = stripedImage(width: 8, height: 8) else {
            failures.append("synthetic image creation")
            return
        }

        guard let top = ImageRenderer.render(
            capture: source,
            screenSize: CGSize(width: 4, height: 4),
            selection: CGRect(x: 0, y: 0, width: 4, height: 2),
            annotations: [],
            downscaleRetina: false
        ), let topBitmap = bitmap(from: top) else {
            failures.append("top crop rendering")
            return
        }

        if topBitmap.pixelsWide != 8 || topBitmap.pixelsHigh != 4 {
            failures.append("Retina pixel dimensions")
        }
        if !allPixels(in: topBitmap, match: { $0.redComponent > 0.9 && $0.blueComponent < 0.1 }) {
            failures.append("top crop orientation")
        }

        guard let bottom = ImageRenderer.render(
            capture: source,
            screenSize: CGSize(width: 4, height: 4),
            selection: CGRect(x: 0, y: 2, width: 4, height: 2),
            annotations: [],
            downscaleRetina: true
        ), let bottomBitmap = bitmap(from: bottom) else {
            failures.append("bottom crop rendering")
            return
        }
        if bottomBitmap.pixelsWide != 4 || bottomBitmap.pixelsHigh != 2 {
            failures.append("downscaled pixel dimensions")
        }
        if !allPixels(in: bottomBitmap, match: { $0.blueComponent > 0.9 && $0.redComponent < 0.1 }) {
            failures.append("bottom crop orientation")
        }
    }

    private static func checkAsymmetricRendererOrientation(failures: inout [String]) {
        guard let source = quadrantImage(width: 8, height: 8),
              let rendered = ImageRenderer.render(
                  capture: source,
                  screenSize: CGSize(width: 8, height: 8),
                  selection: CGRect(x: 0, y: 0, width: 8, height: 8),
                  annotations: [],
                  downscaleRetina: false
              ),
              let sourceBitmap = bitmap(from: NSImage(cgImage: source, size: CGSize(width: 8, height: 8))),
              let renderedBitmap = bitmap(from: rendered),
              let pngData = ImageRenderer.pngData(from: rendered),
              let pngBitmap = NSBitmapImageRep(data: pngData) else {
            failures.append("asymmetric orientation rendering")
            return
        }

        for point in [CGPoint(x: 1, y: 1), CGPoint(x: 6, y: 1),
                      CGPoint(x: 1, y: 6), CGPoint(x: 6, y: 6)] {
            guard let expected = sourceBitmap.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB),
                  let actual = renderedBitmap.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB),
                  let exported = pngBitmap.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB),
                  colorsMatch(expected, actual),
                  colorsMatch(expected, exported) else {
                failures.append("asymmetric image orientation")
                return
            }
        }
    }

    private static func stripedImage(width: Int, height: Int) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let topHalf = y < height / 2
                bytes[index] = topHalf ? 255 : 0
                bytes[index + 1] = 0
                bytes[index + 2] = topHalf ? 0 : 255
                bytes[index + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static func quadrantImage(width: Int, height: Int) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let color: (UInt8, UInt8, UInt8)
                switch (x < width / 2, y < height / 2) {
                case (true, true): color = (255, 0, 0)
                case (false, true): color = (0, 255, 0)
                case (true, false): color = (0, 0, 255)
                case (false, false): color = (255, 255, 0)
                }
                bytes[index] = color.0
                bytes[index + 1] = color.1
                bytes[index + 2] = color.2
                bytes[index + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static func solidImage(width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.setFillColor(NSColor.windowBackgroundColor.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func bitmap(from image: NSImage) -> NSBitmapImageRep? {
        guard let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)
    }

    private static func allPixels(
        in bitmap: NSBitmapImageRep,
        match predicate: (NSColor) -> Bool
    ) -> Bool {
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      predicate(color) else { return false }
            }
        }
        return true
    }

    private static func colorsMatch(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
        abs(lhs.redComponent - rhs.redComponent) < 0.01
            && abs(lhs.greenComponent - rhs.greenComponent) < 0.01
            && abs(lhs.blueComponent - rhs.blueComponent) < 0.01
            && abs(lhs.alphaComponent - rhs.alphaComponent) < 0.01
    }
}
