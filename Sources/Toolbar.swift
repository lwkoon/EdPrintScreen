import AppKit

final class ToolButton: NSButton {
    var isActive = false { didSet { needsDisplay = true } }
    private var hovering = false { didSet { needsDisplay = true } }
    private let handler: (ToolButton) -> Void

    init(symbol: String, tip: String, handler: @escaping (ToolButton) -> Void) {
        self.handler = handler
        super.init(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
        imagePosition = .imageOnly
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
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5).fill()
        }
        super.draw(dirtyRect)
    }
}

final class ToolbarView: NSView {
    init(buttons: [ToolButton], vertical: Bool) {
        let pad: CGFloat = 4, side: CGFloat = 30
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
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.windowBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}
