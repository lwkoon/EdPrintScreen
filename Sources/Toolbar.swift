import AppKit

/// Sizes the on-screen controls to the display they are on.
enum UIScale {
    /// 1 on laptop and Full HD screens, growing in quarter steps to 2 on an unscaled 4K display.
    static func factor(for screen: CGSize) -> CGFloat {
        let raw = min(screen.width / 1800, screen.height / 1080)
        return min(max((raw * 4).rounded(.down) / 4, 1), 2)
    }
}

final class ToolButton: NSButton {
    private let symbol: NSImage?
    var isActive = false { didSet { needsDisplay = true } }
    private var hovering = false { didSet { needsDisplay = true } }
    private let handler: (ToolButton) -> Void

    init(symbol: String, tip: String, scale: CGFloat, handler: @escaping (ToolButton) -> Void) {
        self.handler = handler
        self.symbol = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(.init(pointSize: 15 * scale, weight: .regular))
        let side = (30 * scale).rounded()
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        title = ""
        isBordered = false
        toolTip = tip
        setAccessibilityLabel(tip)
        contentTintColor = .labelColor
        refusesFirstResponder = true
        target = self
        action = #selector(fire)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler(self) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        if isActive || hovering {
            (isActive ? NSColor.controlAccentColor.withAlphaComponent(0.35)
                      : NSColor.labelColor.withAlphaComponent(0.12)).setFill()
            let radius = bounds.width / 6
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius).fill()
        }
        // Not left to NSButtonCell: on 1x displays it cuts off the symbol's top and bottom strokes.
        let tint = contentTintColor ?? .labelColor
        guard let icon = symbol?.withSymbolConfiguration(
            symbol!.symbolConfiguration.applying(.init(paletteColors: [tint]))) else { return }
        let size = icon.size
        let origin = NSPoint(x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded())
        icon.draw(in: NSRect(origin: origin, size: size), from: .zero, operation: .sourceOver,
                  fraction: isHighlighted ? 0.6 : 1, respectFlipped: true, hints: nil)
    }
}

final class ToolbarView: NSView {
    private let radius: CGFloat

    init(buttons: [ToolButton], vertical: Bool, scale: CGFloat) {
        let pad = (4 * scale).rounded(), side = buttons.first?.frame.width ?? 0
        radius = 8 * scale
        let length = CGFloat(buttons.count) * side + pad * 2
        super.init(frame: NSRect(x: 0, y: 0, width: vertical ? side + pad * 2 : length,
                                 height: vertical ? length : side + pad * 2))
        wantsLayer = true
        for (i, b) in buttons.enumerated() {
            let offset = pad + CGFloat(i) * side
            b.setFrameOrigin(vertical ? NSPoint(x: pad, y: offset) : NSPoint(x: offset, y: pad))
            addSubview(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Swallow clicks and use the arrow between buttons, so they never reach the selection below.
    override func mouseDown(with event: NSEvent) {}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
    }
    override func mouseEntered(with event: NSEvent) { NSCursor.arrow.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.arrow.set() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        NSColor.windowBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}
