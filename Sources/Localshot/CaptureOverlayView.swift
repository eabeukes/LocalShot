import AppKit

@MainActor
protocol CaptureOverlayViewDelegate: AnyObject {
    func overlayViewWillBeginSelection(_ view: CaptureOverlayView)
    func overlayViewDidCancel(_ view: CaptureOverlayView)
    func overlayView(_ view: CaptureOverlayView, perform action: CaptureOverlayView.OutputAction)
}

struct CaptureToolbarLayout: Equatable {
    enum Anchor: Equatable {
        case lowerRight
        case lowerLeft
        case insideRight
    }

    let vertical: CGRect
    let horizontal: CGRect
    let anchor: Anchor

    static func calculate(
        selection: CGRect,
        bounds: CGRect,
        verticalSize: CGSize,
        horizontalSize: CGSize,
        gap: CGFloat,
        margin: CGFloat
    ) -> CaptureToolbarLayout {
        let safeBounds = bounds.insetBy(dx: margin, dy: margin)
        let verticalY = min(
            max(safeBounds.minY, selection.maxY - verticalSize.height),
            safeBounds.maxY - verticalSize.height
        )

        let belowY = selection.maxY + gap
        let aboveY = selection.minY - gap - horizontalSize.height
        let horizontalY: CGFloat
        if belowY + horizontalSize.height <= safeBounds.maxY {
            horizontalY = belowY
        } else if aboveY >= safeBounds.minY {
            horizontalY = aboveY
        } else {
            horizontalY = safeBounds.maxY - horizontalSize.height
        }

        let rightVertical = CGRect(
            x: selection.maxX + gap,
            y: verticalY,
            width: verticalSize.width,
            height: verticalSize.height
        )
        let rightHorizontal = CGRect(
            x: selection.maxX - horizontalSize.width,
            y: horizontalY,
            width: horizontalSize.width,
            height: horizontalSize.height
        )
        if safeBounds.contains(rightVertical), safeBounds.contains(rightHorizontal) {
            return CaptureToolbarLayout(
                vertical: rightVertical,
                horizontal: rightHorizontal,
                anchor: .lowerRight
            )
        }

        let leftVertical = CGRect(
            x: selection.minX - gap - verticalSize.width,
            y: verticalY,
            width: verticalSize.width,
            height: verticalSize.height
        )
        let leftHorizontal = CGRect(
            x: selection.minX,
            y: horizontalY,
            width: horizontalSize.width,
            height: horizontalSize.height
        )
        if safeBounds.contains(leftVertical), safeBounds.contains(leftHorizontal) {
            return CaptureToolbarLayout(
                vertical: leftVertical,
                horizontal: leftHorizontal,
                anchor: .lowerLeft
            )
        }

        var insideVertical = CGRect(
            x: safeBounds.maxX - verticalSize.width,
            y: verticalY,
            width: verticalSize.width,
            height: verticalSize.height
        )
        var insideHorizontal = CGRect(
            x: insideVertical.minX - gap - horizontalSize.width,
            y: safeBounds.maxY - horizontalSize.height,
            width: horizontalSize.width,
            height: horizontalSize.height
        )
        if insideHorizontal.minX < safeBounds.minX {
            insideVertical.origin.x = safeBounds.minX
            insideHorizontal.origin.x = insideVertical.maxX + gap
        }
        insideHorizontal.origin.x = min(
            max(safeBounds.minX, insideHorizontal.minX),
            safeBounds.maxX - horizontalSize.width
        )
        if insideVertical.intersects(insideHorizontal) {
            insideHorizontal.origin.y = max(
                safeBounds.minY,
                insideVertical.minY - gap - horizontalSize.height
            )
        }

        return CaptureToolbarLayout(
            vertical: insideVertical,
            horizontal: insideHorizontal,
            anchor: .insideRight
        )
    }
}

@MainActor
final class CaptureOverlayView: NSView, NSTextFieldDelegate {
    enum OutputAction: Equatable {
        case share
        case printImage
        case copy
        case save
    }

    private enum Command: Equatable {
        case tool(AnnotationTool)
        case color
        case undo
        case output(OutputAction)
        case close
    }

    private enum Interaction {
        case selecting(anchor: CGPoint)
        case moving(lastPoint: CGPoint)
        case resizing(handle: SelectionHandle, lastPoint: CGPoint)
        case drawing(tool: AnnotationTool, start: CGPoint, points: [CGPoint])
    }

    weak var delegate: CaptureOverlayViewDelegate?

    let capture: CGImage
    private let captureImage: NSImage
    private(set) var selection: CGRect?
    private(set) var annotations: [Annotation] = []

    private var interaction: Interaction?
    private var selectedTool: AnnotationTool?
    private var selectedColor = NSColor.systemRed
    private var hoveredCommand: Command?
    private var commandRects: [(CGRect, Command)] = []
    private var textEditor: NSTextField?
    private var textOrigin: CGPoint?

    /// `NSColorPanel.shared` lives for the life of the process and keeps
    /// whatever was last handed to `setTarget(_:)`. It exposes no target
    /// getter, so track ownership here to know when clearing it is safe.
    private static weak var colorPanelOwner: CaptureOverlayView?

    private let handleSize: CGFloat = 9
    private let buttonSize: CGFloat = 42
    private let toolbarGap: CGFloat = 6
    private let toolbarMargin: CGFloat = 6

    // `draw()` runs on every mouse-moved and mouse-dragged event, so anything
    // built per frame is rebuilt tens of times a second. These are immutable
    // once created, so they are shared rather than reallocated.
    private static let buttonForegroundColor = NSColor(calibratedWhite: 0.1, alpha: 1)

    private static let toolbarFillColor = NSColor(calibratedWhite: 0.94, alpha: 0.96)

    private static let toolbarShadow: NSShadow = {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = CGSize(width: 0, height: -3)
        return shadow
    }()

    private static let toolbarGradient = NSGradient(
        starting: NSColor(calibratedWhite: 0.99, alpha: 0.92),
        ending: NSColor(calibratedWhite: 0.91, alpha: 0.92)
    )

    private static let dimensionAttributes: [NSAttributedString.Key: Any] = [
        .foregroundColor: NSColor.white,
        .font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .medium)
    ]

    private static let badgeFillColor = NSColor(calibratedWhite: 0.12, alpha: 0.9)

    private static let instructionAttributes: [NSAttributedString.Key: Any] = [
        .foregroundColor: NSColor.white,
        .font: NSFont.systemFont(ofSize: 22, weight: .medium),
        .shadow: {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
            shadow.shadowBlurRadius = 4
            return shadow
        }()
    ]

    private static let textToolAttributes: [NSAttributedString.Key: Any] = [
        .foregroundColor: CaptureOverlayView.buttonForegroundColor,
        .font: NSFont.systemFont(ofSize: 19, weight: .medium)
    ]

    private static let dimmingColor = NSColor.black.withAlphaComponent(0.38)

    /// Configured SF Symbols for the toolbars. Building these per frame meant
    /// 13 symbol lookups and 13 configured copies for every redraw.
    private static var symbolImages: [String: NSImage] = [:]

    private static func toolbarSymbol(named name: String) -> NSImage? {
        if let cached = symbolImages[name] {
            return cached
        }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        let configured = image.withSymbolConfiguration(.init(pointSize: 22, weight: .medium)) ?? image
        configured.isTemplate = true
        symbolImages[name] = configured
        return configured
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame frameRect: NSRect, capture: CGImage) {
        self.capture = capture
        captureImage = NSImage(cgImage: capture, size: frameRect.size)
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        window?.acceptsMouseMovedEvents = true
        if window != nil {
            NSCursor.crosshair.set()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let command = command(at: point)
        if hoveredCommand != command {
            hoveredCommand = command
            needsDisplay = true
        }
        if command != nil {
            NSCursor.pointingHand.set()
        } else if let selection, let handle = handle(at: point, in: selection) {
            cursor(for: handle).set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 {
            delegate?.overlayViewDidCancel(self)
        } else if modifiers.contains(.command), event.charactersIgnoringModifiers == "c" {
            delegate?.overlayView(self, perform: .copy)
        } else if modifiers.contains(.command), event.charactersIgnoringModifiers == "s" {
            delegate?.overlayView(self, perform: .save)
        } else if modifiers.contains(.command), event.charactersIgnoringModifiers == "p" {
            delegate?.overlayView(self, perform: .printImage)
        } else if modifiers.contains(.command), event.charactersIgnoringModifiers == "z" {
            undo()
        } else {
            super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        commitTextEditor()
        let point = convert(event.locationInWindow, from: nil)

        if let command = command(at: point) {
            perform(command)
            return
        }

        guard let selection else {
            delegate?.overlayViewWillBeginSelection(self)
            annotations.removeAll()
            self.selection = CGRect(origin: point, size: .zero)
            interaction = .selecting(anchor: point)
            hoveredCommand = nil
            needsDisplay = true
            return
        }

        if let handle = handle(at: point, in: selection) {
            interaction = .resizing(handle: handle, lastPoint: point)
            hoveredCommand = nil
            needsDisplay = true
            return
        }

        if isNearSelectionBorder(point, selection: selection) {
            interaction = .moving(lastPoint: point)
            hoveredCommand = nil
            needsDisplay = true
            return
        }

        if selection.contains(point) {
            if selectedTool == .text {
                beginTextEditor(at: point)
            } else if let selectedTool {
                interaction = .drawing(tool: selectedTool, start: point, points: [point])
            } else {
                interaction = .moving(lastPoint: point)
                hoveredCommand = nil
                needsDisplay = true
            }
            return
        }

        delegate?.overlayViewWillBeginSelection(self)
        annotations.removeAll()
        self.selection = CGRect(origin: point, size: .zero)
        interaction = .selecting(anchor: point)
        hoveredCommand = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let interaction else { return }

        switch interaction {
        case let .selecting(anchor):
            selection = constrained(CGRect(
                x: min(anchor.x, point.x),
                y: min(anchor.y, point.y),
                width: abs(point.x - anchor.x),
                height: abs(point.y - anchor.y)
            ))

        case let .moving(lastPoint):
            guard var selection else { return }
            let delta = CGPoint(x: point.x - lastPoint.x, y: point.y - lastPoint.y)
            selection.origin.x += delta.x
            selection.origin.y += delta.y
            self.selection = constrainedKeepingSize(selection)
            self.interaction = .moving(lastPoint: point)

        case let .resizing(handle, lastPoint):
            guard let selection else { return }
            let delta = CGPoint(x: point.x - lastPoint.x, y: point.y - lastPoint.y)
            self.selection = constrained(handle.resized(rect: selection, by: delta))
            self.interaction = .resizing(handle: handle, lastPoint: point)

        case let .drawing(tool, start, points):
            var updatedPoints = points
            updatedPoints.append(clampedToSelection(point))
            self.interaction = .drawing(tool: tool, start: start, points: updatedPoints)
        }

        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = clampedToSelection(convert(event.locationInWindow, from: nil))
        guard let interaction else { return }

        switch interaction {
        case .selecting:
            if let selection, selection.width < 3 || selection.height < 3 {
                self.selection = nil
            }
        case .moving, .resizing:
            break
        case let .drawing(tool, start, points):
            finishDrawing(tool: tool, start: start, end: point, points: points + [point])
        }

        self.interaction = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        captureImage.draw(
            in: bounds,
            from: CGRect(origin: .zero, size: captureImage.size),
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )

        CaptureOverlayView.dimmingColor.setFill()
        bounds.fill()
        commandRects.removeAll(keepingCapacity: true)

        guard let selection, selection.width >= 1, selection.height >= 1 else {
            drawInstruction()
            return
        }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: selection).addClip()
        captureImage.draw(
            in: bounds,
            from: CGRect(origin: .zero, size: captureImage.size),
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        for annotation in annotations {
            annotation.draw()
        }
        drawInteractionPreview()
        NSGraphicsContext.restoreGraphicsState()

        drawSelectionBorder(selection)
        drawDimensionBadge(selection)
        if !isRepositioningSelection {
            drawToolbars(for: selection)
        }
    }

    private var isRepositioningSelection: Bool {
        guard let interaction else { return false }
        switch interaction {
        case .selecting, .moving, .resizing:
            return true
        case .drawing:
            return false
        }
    }

    func renderedImage(downscaleRetina: Bool) -> NSImage? {
        commitTextEditor()
        guard let selection else { return nil }
        return ImageRenderer.render(
            capture: capture,
            screenSize: bounds.size,
            selection: selection,
            annotations: annotations,
            downscaleRetina: downscaleRetina
        )
    }

    /// Detaches everything outside this view that points back at it, so the
    /// view — and the full-resolution capture it holds — can be released once
    /// its panel closes.
    func prepareForRemoval() {
        relinquishColorPanel()
        textEditor?.removeFromSuperview()
        textEditor = nil
        textOrigin = nil
        delegate = nil
    }

    private func relinquishColorPanel() {
        guard CaptureOverlayView.colorPanelOwner === self else { return }
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        CaptureOverlayView.colorPanelOwner = nil
    }

    func clearSelection() {
        textEditor?.removeFromSuperview()
        textEditor = nil
        textOrigin = nil
        selection = nil
        annotations.removeAll()
        interaction = nil
        hoveredCommand = nil
        commandRects.removeAll()
        needsDisplay = true
    }

    private func finishDrawing(
        tool: AnnotationTool,
        start: CGPoint,
        end: CGPoint,
        points: [CGPoint]
    ) {
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        switch tool {
        case .pencil:
            annotations.append(.path(points: points, color: selectedColor, width: 3, opacity: 1))
        case .line:
            annotations.append(.line(from: start, to: end, color: selectedColor, width: 3, arrow: false))
        case .arrow:
            annotations.append(.line(from: start, to: end, color: selectedColor, width: 3, arrow: true))
        case .ellipse:
            annotations.append(.ellipse(rect: rect, color: selectedColor, width: 3))
        case .rectangle:
            annotations.append(.rectangle(rect: rect, color: selectedColor, width: 3))
        case .highlighter:
            annotations.append(.path(points: points, color: selectedColor, width: 18, opacity: 0.42))
        case .text:
            break
        }
    }

    private func drawInteractionPreview() {
        guard case let .drawing(tool, start, points) = interaction,
              let end = points.last else { return }
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        let preview: Annotation
        switch tool {
        case .pencil:
            preview = .path(points: points, color: selectedColor, width: 3, opacity: 1)
        case .line:
            preview = .line(from: start, to: end, color: selectedColor, width: 3, arrow: false)
        case .arrow:
            preview = .line(from: start, to: end, color: selectedColor, width: 3, arrow: true)
        case .ellipse:
            preview = .ellipse(rect: rect, color: selectedColor, width: 3)
        case .rectangle:
            preview = .rectangle(rect: rect, color: selectedColor, width: 3)
        case .highlighter:
            preview = .path(points: points, color: selectedColor, width: 18, opacity: 0.42)
        case .text:
            return
        }
        preview.draw()
    }

    private func drawSelectionBorder(_ selection: CGRect) {
        NSColor.white.setStroke()
        let underlay = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
        underlay.lineWidth = 2
        underlay.stroke()

        NSColor.black.setStroke()
        let border = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
        border.setLineDash([5, 4], count: 2, phase: 0)
        border.lineWidth = 1
        border.stroke()

        for handle in SelectionHandle.allCases {
            let rect = handleRect(for: handle, in: selection)
            NSColor.white.setFill()
            rect.fill()
            NSColor.black.setFill()
            rect.insetBy(dx: 1.5, dy: 1.5).fill()
        }
    }

    private func drawDimensionBadge(_ selection: CGRect) {
        let scale = LocalshotSettings.downscaleRetinaScreens ? 1 : CGFloat(capture.width) / bounds.width
        let dimensions = "\(Int((selection.width * scale).rounded()))×\(Int((selection.height * scale).rounded()))"
        let attributes = CaptureOverlayView.dimensionAttributes
        let textSize = dimensions.size(withAttributes: attributes)
        var badge = CGRect(
            x: selection.minX,
            y: selection.minY - textSize.height - 14,
            width: textSize.width + 22,
            height: textSize.height + 10
        )
        if badge.minY < 6 {
            badge.origin.y = selection.minY + 7
        }
        badge.origin.x = min(max(6, badge.origin.x), bounds.maxX - badge.width - 6)

        let path = NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4)
        CaptureOverlayView.badgeFillColor.setFill()
        path.fill()
        dimensions.draw(
            at: CGPoint(x: badge.minX + 11, y: badge.minY + 5),
            withAttributes: attributes
        )
    }

    private func drawInstruction() {
        let text = "Click and drag to select an area"
        let attributes = CaptureOverlayView.instructionAttributes
        let size = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
            withAttributes: attributes
        )
    }

    private func drawToolbars(for selection: CGRect) {
        let rightCommands: [Command] = AnnotationTool.allCases.map(Command.tool) + [.color, .undo]
        let bottomCommands: [Command] = [
            .output(.share),
            .output(.printImage),
            .output(.copy),
            .output(.save),
            .close
        ]
        let layout = CaptureToolbarLayout.calculate(
            selection: selection,
            bounds: bounds,
            verticalSize: CGSize(
                width: buttonSize,
                height: CGFloat(rightCommands.count) * buttonSize
            ),
            horizontalSize: CGSize(
                width: CGFloat(bottomCommands.count) * buttonSize,
                height: buttonSize
            ),
            gap: toolbarGap,
            margin: toolbarMargin
        )

        drawToolbarBackground(layout.vertical)
        drawHorizontalDivider(
            in: layout.vertical,
            y: layout.vertical.minY + CGFloat(AnnotationTool.allCases.count - 1) * buttonSize
        )
        drawHorizontalDivider(
            in: layout.vertical,
            y: layout.vertical.maxY - buttonSize
        )
        for (index, command) in rightCommands.enumerated() {
            drawButton(command, in: CGRect(
                x: layout.vertical.minX,
                y: layout.vertical.minY + CGFloat(index) * buttonSize,
                width: buttonSize,
                height: buttonSize
            ))
        }

        drawToolbarBackground(layout.horizontal)
        for index in 1..<bottomCommands.count {
            drawVerticalDivider(
                in: layout.horizontal,
                x: layout.horizontal.minX + CGFloat(index) * buttonSize
            )
        }
        for (index, command) in bottomCommands.enumerated() {
            drawButton(command, in: CGRect(
                x: layout.horizontal.minX + CGFloat(index) * buttonSize,
                y: layout.horizontal.minY,
                width: buttonSize,
                height: buttonSize
            ))
        }
    }

    private func drawToolbarBackground(_ rect: CGRect) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSGraphicsContext.saveGraphicsState()
        CaptureOverlayView.toolbarShadow.set()
        CaptureOverlayView.toolbarFillColor.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        CaptureOverlayView.toolbarGradient?.draw(in: path, angle: 90)

        let outline = NSBezierPath(
            roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
            xRadius: 9.5,
            yRadius: 9.5
        )
        NSColor.black.withAlphaComponent(0.2).setStroke()
        outline.lineWidth = 1 / (window?.backingScaleFactor ?? 2)
        outline.stroke()
    }

    private func drawHorizontalDivider(in rect: CGRect, y: CGFloat) {
        NSColor.black.withAlphaComponent(0.14).setStroke()
        let path = NSBezierPath()
        path.move(to: CGPoint(x: rect.minX + 9, y: y))
        path.line(to: CGPoint(x: rect.maxX - 9, y: y))
        path.lineWidth = 1 / (window?.backingScaleFactor ?? 2)
        path.stroke()
    }

    private func drawVerticalDivider(in rect: CGRect, x: CGFloat) {
        NSColor.black.withAlphaComponent(0.12).setStroke()
        let path = NSBezierPath()
        path.move(to: CGPoint(x: x, y: rect.minY + 8))
        path.line(to: CGPoint(x: x, y: rect.maxY - 8))
        path.lineWidth = 1 / (window?.backingScaleFactor ?? 2)
        path.stroke()
    }

    private func drawButton(_ command: Command, in rect: CGRect) {
        commandRects.append((rect, command))
        let isSelected: Bool
        if case let .tool(tool) = command {
            isSelected = tool == selectedTool
        } else {
            isSelected = false
        }

        if isSelected {
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 8, yRadius: 8).fill()
        } else if command == hoveredCommand {
            NSColor.black.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 8, yRadius: 8).fill()
        }

        if command == .color {
            selectedColor.setFill()
            let swatch = NSBezierPath(roundedRect: rect.insetBy(dx: 10, dy: 10), xRadius: 4, yRadius: 4)
            swatch.fill()
            NSColor.black.withAlphaComponent(0.45).setStroke()
            swatch.lineWidth = 1 / (window?.backingScaleFactor ?? 2)
            swatch.stroke()
            return
        }

        let foregroundColor = CaptureOverlayView.buttonForegroundColor
        if command == .tool(.text) {
            let text = "Aa"
            let attributes = CaptureOverlayView.textToolAttributes
            let size = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                withAttributes: attributes
            )
            return
        }

        let symbol: String
        switch command {
        case let .tool(tool): symbol = tool.symbolName
        case .color: return
        case .undo: symbol = "arrow.uturn.backward"
        case .output(.share): symbol = "square.and.arrow.up"
        case .output(.printImage): symbol = "printer"
        case .output(.copy): symbol = "doc.on.doc"
        case .output(.save): symbol = "square.and.arrow.down"
        case .close: symbol = "xmark"
        }

        guard let configured = CaptureOverlayView.toolbarSymbol(named: symbol) else { return }
        let naturalSize = configured.size
        guard naturalSize.width > 0, naturalSize.height > 0 else { return }
        let scale = min(24 / naturalSize.width, 24 / naturalSize.height)
        let iconSize = CGSize(
            width: naturalSize.width * scale,
            height: naturalSize.height * scale
        )
        foregroundColor.set()
        configured.draw(
            in: CGRect(
                x: rect.midX - iconSize.width / 2,
                y: rect.midY - iconSize.height / 2,
                width: iconSize.width,
                height: iconSize.height
            ),
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    private func command(at point: CGPoint) -> Command? {
        commandRects.last(where: { $0.0.contains(point) })?.1
    }

    private func perform(_ command: Command) {
        switch command {
        case let .tool(tool):
            selectedTool = tool
        case .color:
            let panel = NSColorPanel.shared
            panel.setTarget(self)
            panel.setAction(#selector(colorChanged(_:)))
            CaptureOverlayView.colorPanelOwner = self
            panel.color = selectedColor
            if let window {
                panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                if panel.parent !== window {
                    panel.parent?.removeChildWindow(panel)
                    window.addChildWindow(panel, ordered: .above)
                }
            }
            NSApp.activate(ignoringOtherApps: true)
            panel.orderFrontRegardless()
        case .undo:
            undo()
        case let .output(action):
            delegate?.overlayView(self, perform: action)
        case .close:
            delegate?.overlayViewDidCancel(self)
        }
        needsDisplay = true
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        selectedColor = sender.color.usingColorSpace(.deviceRGB) ?? sender.color
        needsDisplay = true
    }

    private func undo() {
        if !annotations.isEmpty {
            annotations.removeLast()
            needsDisplay = true
        }
    }

    private func beginTextEditor(at point: CGPoint) {
        let editor = NSTextField(frame: CGRect(x: point.x, y: point.y, width: 220, height: 32))
        editor.isBordered = false
        editor.drawsBackground = false
        editor.focusRingType = .none
        editor.font = .systemFont(ofSize: 22, weight: .medium)
        editor.textColor = selectedColor
        editor.delegate = self
        editor.placeholderString = "Type text"
        addSubview(editor)
        textEditor = editor
        textOrigin = point
        window?.makeFirstResponder(editor)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commitTextEditor()
    }

    private func commitTextEditor() {
        guard let editor = textEditor else { return }
        if !editor.stringValue.isEmpty, let origin = textOrigin {
            annotations.append(.text(
                origin: origin,
                value: editor.stringValue,
                color: selectedColor,
                fontSize: 22
            ))
        }
        editor.removeFromSuperview()
        textEditor = nil
        textOrigin = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    private func handleRect(for handle: SelectionHandle, in selection: CGRect) -> CGRect {
        let point = handle.point(in: selection)
        return CGRect(
            x: point.x - handleSize / 2,
            y: point.y - handleSize / 2,
            width: handleSize,
            height: handleSize
        )
    }

    private func handle(at point: CGPoint, in selection: CGRect) -> SelectionHandle? {
        SelectionHandle.allCases.first {
            handleRect(for: $0, in: selection).insetBy(dx: -3, dy: -3).contains(point)
        }
    }

    private func isNearSelectionBorder(_ point: CGPoint, selection: CGRect) -> Bool {
        selection.insetBy(dx: -6, dy: -6).contains(point)
            && !selection.insetBy(dx: 8, dy: 8).contains(point)
    }

    private func clampedToSelection(_ point: CGPoint) -> CGPoint {
        guard let selection else { return point }
        return CGPoint(
            x: min(max(selection.minX, point.x), selection.maxX),
            y: min(max(selection.minY, point.y), selection.maxY)
        )
    }

    private func constrained(_ rect: CGRect) -> CGRect {
        rect.standardized.intersection(bounds)
    }

    private func constrainedKeepingSize(_ rect: CGRect) -> CGRect {
        var result = rect
        result.origin.x = min(max(bounds.minX, result.minX), bounds.maxX - result.width)
        result.origin.y = min(max(bounds.minY, result.minY), bounds.maxY - result.height)
        return result
    }

    private func cursor(for handle: SelectionHandle) -> NSCursor {
        switch handle {
        case .top, .bottom: .resizeUpDown
        case .left, .right: .resizeLeftRight
        case .topLeft, .bottomRight: .crosshair
        case .topRight, .bottomLeft: .crosshair
        }
    }
}
