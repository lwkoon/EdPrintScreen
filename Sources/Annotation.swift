import AppKit

enum Tool: Int, CaseIterable {
    case pen, line, arrow, rectangle, ellipse, mosaicRectangle, mosaicEllipse, marker, text
}

/// One drawn element, stored in the overlay's flipped (top-left origin) point coordinates.
struct Annotation {
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var points: [CGPoint] = []
    var text = ""

    static func font(forWidth width: CGFloat) -> NSFont {
        .systemFont(ofSize: 10 + width * 3, weight: .medium)
    }

    /// Shift snaps lines to 45° steps and boxes to squares.
    mutating func update(to p: CGPoint, constrained: Bool) {
        guard let start = points.first else { return }
        switch tool {
        case .pen:
            points.append(p)
        case .marker where !constrained:
            points.append(p)
        case .line, .arrow, .marker:
            points = [start, constrained ? Self.snapAngle(from: start, to: p) : p]
        case .rectangle, .ellipse, .mosaicRectangle, .mosaicEllipse:
            var end = p
            if constrained {
                let side = max(abs(p.x - start.x), abs(p.y - start.y))
                end = CGPoint(x: start.x + (p.x < start.x ? -side : side),
                              y: start.y + (p.y < start.y ? -side : side))
            }
            points = [start, end]
        case .text:
            break
        }
    }

    private static func snapAngle(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let length = hypot(b.x - a.x, b.y - a.y)
        let step = CGFloat.pi / 4
        let angle = (atan2(b.y - a.y, b.x - a.x) / step).rounded() * step
        return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
    }

    /// Draws into the current (flipped) NSGraphicsContext.
    func draw(mosaic: Mosaic) {
        guard let first = points.first else { return }
        let last = points.last ?? first
        color.set()
        let path = NSBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        switch tool {
        case .pen:
            addSmoothed(to: path)
            path.stroke()
        case .marker:
            // One stroked path, so self-overlap does not darken the highlight.
            color.withAlphaComponent(0.4).setStroke()
            path.lineWidth = width * 5
            path.lineCapStyle = .butt
            addSmoothed(to: path)
            path.stroke()
        case .line:
            path.move(to: first)
            path.line(to: last)
            path.stroke()
        case .arrow:
            drawArrow(path, from: first, to: last)
        case .rectangle:
            path.lineJoinStyle = .miter
            path.appendRect(CGRect(from: first, to: last))
            path.stroke()
        case .ellipse:
            path.appendOval(in: CGRect(from: first, to: last))
            path.stroke()
        case .mosaicRectangle:
            path.appendRect(CGRect(from: first, to: last))
            mosaic.fill(path, cell: Mosaic.cell(forWidth: width))
        case .mosaicEllipse:
            path.appendOval(in: CGRect(from: first, to: last))
            mosaic.fill(path, cell: Mosaic.cell(forWidth: width))
        case .text:
            (text as NSString).draw(at: first, withAttributes: [
                .font: Self.font(forWidth: width), .foregroundColor: color,
            ])
        }
    }

    private func addSmoothed(to path: NSBezierPath) {
        path.move(to: points[0])
        if points.count < 3 {
            path.line(to: points[points.count - 1])
            return
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2,
                              y: (points[i].y + points[i + 1].y) / 2)
            path.curve(to: mid, controlPoint: points[i])
        }
        path.line(to: points[points.count - 1])
    }

    private func drawArrow(_ path: NSBezierPath, from a: CGPoint, to b: CGPoint) {
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return }
        let head = min(length, 8 + width * 3)
        let dx = (b.x - a.x) / length, dy = (b.y - a.y) / length
        let base = CGPoint(x: b.x - dx * head, y: b.y - dy * head)
        path.move(to: a)
        path.line(to: base)
        path.stroke()
        let tip = NSBezierPath()
        tip.move(to: b)
        tip.line(to: CGPoint(x: base.x - dy * head * 0.45, y: base.y + dx * head * 0.45))
        tip.line(to: CGPoint(x: base.x + dy * head * 0.45, y: base.y - dx * head * 0.45))
        tip.close()
        tip.fill()
    }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
