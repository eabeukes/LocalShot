import AppKit

enum AnnotationTool: CaseIterable, Equatable {
    case pencil
    case line
    case arrow
    case ellipse
    case rectangle
    case highlighter
    case text

    var symbolName: String {
        switch self {
        case .pencil: "pencil"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .ellipse: "circle"
        case .rectangle: "rectangle"
        case .highlighter: "highlighter"
        case .text: "textformat"
        }
    }

    var label: String {
        switch self {
        case .pencil: "Freehand"
        case .line: "Line"
        case .arrow: "Arrow"
        case .ellipse: "Ellipse"
        case .rectangle: "Rectangle"
        case .highlighter: "Highlighter"
        case .text: "Text"
        }
    }
}

enum Annotation {
    case path(points: [CGPoint], color: NSColor, width: CGFloat, opacity: CGFloat)
    case line(from: CGPoint, to: CGPoint, color: NSColor, width: CGFloat, arrow: Bool)
    case ellipse(rect: CGRect, color: NSColor, width: CGFloat)
    case rectangle(rect: CGRect, color: NSColor, width: CGFloat)
    case text(origin: CGPoint, value: String, color: NSColor, fontSize: CGFloat)

    func draw() {
        switch self {
        case let .path(points, color, width, opacity):
            guard let first = points.first else { return }
            color.withAlphaComponent(opacity).setStroke()
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = width
            path.move(to: first)
            for point in points.dropFirst() {
                path.line(to: point)
            }
            path.stroke()

        case let .line(from, to, color, width, arrow):
            color.setStroke()
            color.setFill()
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineWidth = width
            path.move(to: from)
            path.line(to: to)
            path.stroke()
            if arrow {
                drawArrowHead(from: from, to: to, color: color, width: width)
            }

        case let .ellipse(rect, color, width):
            color.setStroke()
            let path = NSBezierPath(ovalIn: rect.standardized)
            path.lineWidth = width
            path.stroke()

        case let .rectangle(rect, color, width):
            color.setStroke()
            let path = NSBezierPath(rect: rect.standardized)
            path.lineJoinStyle = .round
            path.lineWidth = width
            path.stroke()

        case let .text(origin, value, color, fontSize):
            let attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: color,
                .font: NSFont.systemFont(ofSize: fontSize, weight: .medium)
            ]
            value.draw(at: origin, withAttributes: attributes)
        }
    }

    private func drawArrowHead(from: CGPoint, to: CGPoint, color: NSColor, width: CGFloat) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let length = max(10, width * 4)
        let spread = CGFloat.pi / 7
        let first = CGPoint(
            x: to.x - length * cos(angle - spread),
            y: to.y - length * sin(angle - spread)
        )
        let second = CGPoint(
            x: to.x - length * cos(angle + spread),
            y: to.y - length * sin(angle + spread)
        )

        color.setStroke()
        let head = NSBezierPath()
        head.lineCapStyle = .round
        head.lineJoinStyle = .round
        head.lineWidth = width
        head.move(to: first)
        head.line(to: to)
        head.line(to: second)
        head.stroke()
    }
}

enum SelectionHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    func resized(rect: CGRect, by delta: CGPoint, minimumSize: CGFloat = 16) -> CGRect {
        var left = rect.minX
        var right = rect.maxX
        var top = rect.minY
        var bottom = rect.maxY

        switch self {
        case .topLeft:
            left += delta.x; top += delta.y
        case .top:
            top += delta.y
        case .topRight:
            right += delta.x; top += delta.y
        case .right:
            right += delta.x
        case .bottomRight:
            right += delta.x; bottom += delta.y
        case .bottom:
            bottom += delta.y
        case .bottomLeft:
            left += delta.x; bottom += delta.y
        case .left:
            left += delta.x
        }

        if right - left < minimumSize {
            if self == .left || self == .topLeft || self == .bottomLeft {
                left = right - minimumSize
            } else {
                right = left + minimumSize
            }
        }
        if bottom - top < minimumSize {
            if self == .top || self == .topLeft || self == .topRight {
                top = bottom - minimumSize
            } else {
                bottom = top + minimumSize
            }
        }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

enum LocalshotSettings {
    static let downscaleRetinaKey = "downscaleRetinaScreens"

    static var downscaleRetinaScreens: Bool {
        get { UserDefaults.standard.bool(forKey: downscaleRetinaKey) }
        set { UserDefaults.standard.set(newValue, forKey: downscaleRetinaKey) }
    }
}
