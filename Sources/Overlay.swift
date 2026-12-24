import AppKit

final class OverlayWindow: NSPanel {
    let overlay: OverlayView

    init(shot: ScreenShot, session: CaptureSession) {
        overlay = OverlayView(image: shot.image, size: shot.screen.frame.size, session: session)
        super.init(contentRect: shot.screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        // Above the menu bar and Dock; menus and tooltips opened from here still land on top.
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        allowsToolTipsWhenApplicationIsInactive = true
        contentView = overlay
        setFrame(shot.screen.frame, display: false)
    }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Subviews that only display; every mouse event belongs to OverlayView.
class PassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class BackdropView: PassthroughView {
    init(image: CGImage, frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resize
        layer?.contents = image
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Dimming, selection border and handles, all composited by the GPU.
final class ChromeView: PassthroughView {
    private let dim = CAShapeLayer(), solid = CAShapeLayer(), dashes = CAShapeLayer(), handles = CAShapeLayer()

    private let grip: CGFloat

    init(frame: NSRect, scale: CGFloat) {
        grip = (3 * scale).rounded()
        super.init(frame: frame)
        wantsLayer = true
        dim.fillRule = .evenOdd
        dim.fillColor = CGColor(gray: 0, alpha: 0.5)
        for l in [solid, dashes] { l.fillColor = nil; l.lineWidth = 1 }
        solid.strokeColor = CGColor(gray: 0, alpha: 1)
        dashes.strokeColor = CGColor(gray: 1, alpha: 1)
        dashes.lineDashPattern = [4, 4]
        handles.fillColor = CGColor(gray: 0, alpha: 1)
        handles.strokeColor = CGColor(gray: 1, alpha: 1)
        for l in [dim, solid, dashes, handles] { layer?.addSublayer(l) }
        update(selection: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for l in [dim, solid, dashes, handles] { l.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    func update(selection: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addRect(bounds)
        let grips = CGMutablePath()
        var border: CGPath?
        if let s = selection {
            path.addRect(s)
            border = CGPath(rect: s.insetBy(dx: -0.5, dy: -0.5), transform: nil)
            for h in Handle.allCases {
                let p = h.position(in: s)
                grips.addRect(CGRect(x: p.x - grip, y: p.y - grip, width: grip * 2, height: grip * 2))
            }
        }
        dim.path = path
        solid.path = border
        dashes.path = border
        handles.path = grips
        CATransaction.commit()
    }
}

/// Draws annotations. Its frame is the selection, so AppKit clips and only backs that area.
final class CanvasView: PassthroughView {
    var annotations: [Annotation] = [] { didSet { needsDisplay = true } }
    private let mosaic: Mosaic

    init(mosaic: Mosaic) {
        self.mosaic = mosaic
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { annotations.forEach { $0.draw(mosaic: mosaic) } }
}

final class BadgeView: PassthroughView {
    private var text = NSAttributedString()
    private let scale: CGFloat

    init(scale: CGFloat) {
        self.scale = scale
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    func set(_ string: String) {
        text = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12 * scale, weight: .medium), .foregroundColor: NSColor.white])
        let s = text.size()
        setFrameSize(NSSize(width: ceil(s.width + 12 * scale), height: ceil(s.height + 6 * scale)))
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4 * scale, yRadius: 4 * scale).fill()
        text.draw(at: NSPoint(x: 6 * scale, y: 3 * scale))
    }
}

enum Handle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    private var unit: CGPoint {
        switch self {
        case .topLeft: CGPoint(x: 0, y: 0)
        case .top: CGPoint(x: 0.5, y: 0)
        case .topRight: CGPoint(x: 1, y: 0)
        case .right: CGPoint(x: 1, y: 0.5)
        case .bottomRight: CGPoint(x: 1, y: 1)
        case .bottom: CGPoint(x: 0.5, y: 1)
        case .bottomLeft: CGPoint(x: 0, y: 1)
        case .left: CGPoint(x: 0, y: 0.5)
        }
    }
    func position(in r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + r.width * unit.x, y: r.minY + r.height * unit.y)
    }
    /// Moves only the edges this handle owns; dragging past the opposite edge flips the box.
    func resize(_ r: CGRect, to p: CGPoint) -> CGRect {
        var a = CGPoint(x: r.minX, y: r.minY), b = CGPoint(x: r.maxX, y: r.maxY)
        if unit.x == 0 { a.x = p.x } else if unit.x == 1 { b.x = p.x }
        if unit.y == 0 { a.y = p.y } else if unit.y == 1 { b.y = p.y }
        return CGRect(from: a, to: b)
    }
    var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition = switch self {
        case .topLeft: .topLeft
        case .top: .top
        case .topRight: .topRight
        case .right: .right
        case .bottomRight: .bottomRight
        case .bottom: .bottom
        case .bottomLeft: .bottomLeft
        case .left: .left
        }
        return .frameResize(position: position, directions: .all)
    }
}

final class OverlayView: NSView, NSTextViewDelegate {
    private enum Drag {
        case select(CGPoint)
        case move(CGPoint, CGRect)
        case resize(Handle, CGRect)
        case draw
    }

    let image: CGImage
    private unowned let session: CaptureSession
    private(set) var selection: CGRect?
    private(set) var annotations: [Annotation] = []
    private var redoStack: [Annotation] = []
    private var current: Annotation?
    private var drag: Drag?
    private var tool: Tool?
    private var editor: NSTextView?

    private let chrome: ChromeView
    private let canvas: CanvasView
    private let ui: CGFloat // Size of the controls on this display
    private let badge: BadgeView, hint: BadgeView
    private var toolButtons: [Tool: ToolButton] = [:]
    private var colorButton: ToolButton!
    private(set) var shareButton: ToolButton!
    private var drawBar: ToolbarView!, actionBar: ToolbarView!

    init(image: CGImage, size: CGSize, session: CaptureSession) {
        self.image = image
        self.session = session
        let frame = NSRect(origin: .zero, size: size)
        ui = UIScale.factor(for: size)
        chrome = ChromeView(frame: frame, scale: ui)
        canvas = CanvasView(mosaic: Mosaic(image: image, size: size))
        badge = BadgeView(scale: ui)
        hint = BadgeView(scale: ui)
        super.init(frame: frame)
        wantsLayer = true
        canvas.clipsToBounds = true
        buildToolbars()
        for v in [BackdropView(image: image, frame: frame), canvas, chrome, badge, hint, drawBar!, actionBar!] as [NSView] {
            addSubview(v)
        }
        hint.set("Select area")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
        refresh()
        hint.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Toolbars

    private func buildToolbars() {
        let specs: [(Tool, String, String)] = [
            (.pen, "pencil", "Pen"), (.line, "line.diagonal", "Line"), (.arrow, "arrow.up.right", "Arrow"),
            (.rectangle, "rectangle", "Rectangle"), (.ellipse, "circle", "Ellipse"),
            (.mosaicRectangle, "checkerboard.rectangle", "Mosaic rectangle"),
            (.mosaicEllipse, "circle.bottomrighthalf.checkered", "Mosaic ellipse"),
            (.marker, "highlighter", "Marker"), (.text, "textformat", "Text"),
        ]
        var column = specs.map { tool, symbol, tip in
            let b = ToolButton(symbol: symbol, tip: tip, scale: ui) { [weak self] _ in self?.toggle(tool) }
            toolButtons[tool] = b
            return b
        }
        colorButton = ToolButton(symbol: "square.fill", tip: "Colour", scale: ui) { [weak self] _ in
            guard let self else { return }
            session.showColorPanel(for: self)
        }
        colorButton.contentTintColor = Settings.color
        column.append(colorButton)
        column.append(ToolButton(symbol: "arrow.uturn.backward", tip: "Undo (⌘Z)", scale: ui) { [weak self] _ in self?.undo() })
        drawBar = ToolbarView(buttons: column, vertical: true, scale: ui)

        func action(_ symbol: String, _ tip: String, _ run: @escaping (CaptureSession, OverlayView) -> Void) -> ToolButton {
            ToolButton(symbol: symbol, tip: tip, scale: ui) { [weak self] _ in
                guard let self else { return }
                run(session, self)
            }
        }
        shareButton = action("square.and.arrow.up", "Share…") { $0.share($1) }
        actionBar = ToolbarView(buttons: [
            shareButton,
            action("magnifyingglass", "Search Google Images (copies, then paste with ⌘V)") { $0.search($1) },
            action("printer", "Print (⌘P)") { $0.printImage($1) },
            action("doc.on.doc", "Copy (⌘C)") { $0.copy($1) },
            action("square.and.arrow.down", "Save (⌘S)") { $0.save($1) },
            action("xmark", "Close (Esc)") { s, _ in s.end() },
        ], vertical: false, scale: ui)
    }

    private func toggle(_ t: Tool) {
        commitText()
        tool = tool == t ? nil : t
        for (k, b) in toolButtons { b.isActive = k == tool }
    }

    func setColor(_ c: NSColor) {
        colorButton.contentTintColor = c
        editor?.textColor = c
        editor?.insertionPointColor = c
    }

    // MARK: State

    func clearSelection() {
        commitText()
        selection = nil
        annotations = []
        redoStack = []
        current = nil
        drag = nil
        refresh()
    }

    func undo() {
        commitText()
        if let last = annotations.popLast() { redoStack.append(last) }
        refresh()
    }

    func redo() {
        if let next = redoStack.popLast() { annotations.append(next) }
        refresh()
    }

    private func add(_ a: Annotation) {
        annotations.append(a)
        redoStack = []
    }

    func render() -> NSBitmapImageRep? {
        commitText()
        guard let selection else { return nil }
        return Export.render(image: image, viewSize: bounds.size, selection: selection,
                             annotations: annotations, downscale: Settings.downscale)
    }

    private func refresh() {
        chrome.update(selection: selection)
        guard let s = selection else {
            for v in [canvas, badge, drawBar!, actionBar!] as [NSView] { v.isHidden = true }
            return
        }
        hint.isHidden = true
        canvas.isHidden = false
        canvas.frame = s
        canvas.setBoundsOrigin(s.origin)
        canvas.annotations = annotations + (current.map { [$0] } ?? [])

        let scale = CGFloat(image.width) / bounds.width
        let out = Settings.downscale ? 1 : scale
        badge.isHidden = false
        badge.set("\(Int((s.width * out).rounded())) × \(Int((s.height * out).rounded()))")
        let above = s.minY - badge.frame.height - 6
        badge.setFrameOrigin(NSPoint(x: min(s.minX, bounds.maxX - badge.frame.width), y: above >= 0 ? above : s.minY + 6))

        let adjusting: Bool = switch drag { case .select, .move, .resize: true; default: false }
        drawBar.isHidden = adjusting
        actionBar.isHidden = adjusting
        placeToolbars(around: s)
    }

    /// Below and to the right of the selection, moving inside it when the screen edge is too close.
    private func placeToolbars(around s: CGRect) {
        let gap: CGFloat = 8, a = actionBar.frame.size, d = drawBar.frame.size
        func clamp(_ v: CGFloat, _ upper: CGFloat) -> CGFloat { max(gap, min(v, upper - gap)) }

        var dx = s.maxX + gap
        if dx + d.width > bounds.maxX { dx = s.maxX - d.width - gap }
        var ay = s.maxY + gap
        if ay + a.height > bounds.maxY { ay = s.maxY - a.height - gap }

        var ax = clamp(s.maxX - a.width, bounds.maxX - a.width)
        ay = clamp(ay, bounds.maxY - a.height)
        dx = clamp(dx, bounds.maxX - d.width)
        let dy = clamp(s.maxY - d.height, bounds.maxY - d.height)
        let drawRect = CGRect(x: dx, y: dy, width: d.width, height: d.height)
        if drawRect.intersects(CGRect(x: ax, y: ay, width: a.width, height: a.height)) {
            ax = dx - gap - a.width
            if ax < gap { ax = dx + d.width + gap }
        }
        actionBar.setFrameOrigin(NSPoint(x: ax, y: ay))
        drawBar.setFrameOrigin(drawRect.origin)
    }

    // MARK: Mouse

    private func location(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.maxX), y: min(max(p.y, 0), bounds.maxY))
    }

    private func handle(at p: CGPoint) -> Handle? {
        guard let s = selection else { return nil }
        return Handle.allCases.first {
            let h = $0.position(in: s)
            return abs(h.x - p.x) <= 6 * ui && abs(h.y - p.y) <= 6 * ui
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let p = location(event)
        if editor != nil { commitText(); return }
        window?.makeFirstResponder(self)

        if let s = selection {
            if let h = handle(at: p) {
                drag = .resize(h, s)
            } else if s.contains(p) {
                guard let tool else { drag = .move(p, s); NSCursor.closedHand.set(); refresh(); return }
                if tool == .text { beginText(at: p); return }
                current = Annotation(tool: tool, color: Settings.color, width: Settings.lineWidth, points: [p])
                drag = .draw
            } else if annotations.isEmpty {
                drag = .select(p) // Never throw away drawings on a stray click outside.
            }
        } else {
            session.overlayDidStartSelecting(self)
            drag = .select(p)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = location(event)
        switch drag {
        case .select(let start):
            selection = snapped(CGRect(from: start, to: p))
        case .move(let start, let origin):
            var r = origin.offsetBy(dx: p.x - start.x, dy: p.y - start.y)
            r.origin.x = min(max(r.minX, 0), bounds.maxX - r.width)
            r.origin.y = min(max(r.minY, 0), bounds.maxY - r.height)
            selection = snapped(r)
        case .resize(let h, let origin):
            let r = snapped(h.resize(origin, to: p))
            if r.width >= 1, r.height >= 1 { selection = r }
        case .draw:
            current?.update(to: p, constrained: event.modifierFlags.contains(.shift))
        case nil:
            return
        }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        if case .draw = drag, let c = current, c.points.count > 1 || c.tool == .pen { add(c) }
        current = nil
        if case .select = drag, let s = selection, s.width < 3 || s.height < 3 { selection = nil }
        drag = nil
        refresh()
        updateCursor(location(event))
    }

    override func rightMouseDown(with event: NSEvent) { session.end() }

    override func mouseMoved(with event: NSEvent) {
        let p = location(event)
        // Take the keyboard on whichever display the pointer is, until something is selected.
        if let w = window, !w.isKeyWindow, !session.hasSelection { w.makeKey() }
        if selection == nil {
            hint.isHidden = false
            hint.setFrameOrigin(NSPoint(x: min(p.x + 14, bounds.maxX - hint.frame.width),
                                        y: min(p.y + 14, bounds.maxY - hint.frame.height)))
        }
        updateCursor(p)
    }

    override func mouseExited(with event: NSEvent) { hint.isHidden = true }

    private func updateCursor(_ p: CGPoint) {
        for bar in [drawBar!, actionBar!] where !bar.isHidden && bar.frame.contains(p) { return NSCursor.arrow.set() }
        if let h = handle(at: p) { h.cursor.set() }
        else if let s = selection, s.contains(p) {
            (tool == nil ? NSCursor.openHand : tool == .text ? .iBeam : .crosshair).set()
        } else { NSCursor.crosshair.set() }
    }

    /// Scroll to change stroke thickness, mosaic cell size or text size.
    override func scrollWheel(with event: NSEvent) {
        guard selection != nil, tool != nil, event.scrollingDeltaY != 0 else { return }
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 0.15 : 1
        Settings.lineWidth = min(max(Settings.lineWidth + (event.scrollingDeltaY > 0 ? step : -step), 1), 20)
        current?.width = Settings.lineWidth
        if let editor { editor.font = Annotation.font(forWidth: Settings.lineWidth); fitEditor() }
        refresh()
    }

    private func snapped(_ r: CGRect) -> CGRect {
        let k = CGFloat(image.width) / bounds.width
        func s(_ v: CGFloat) -> CGFloat { (v * k).rounded() / k }
        return CGRect(from: CGPoint(x: s(r.minX), y: s(r.minY)), to: CGPoint(x: s(r.maxX), y: s(r.maxY)))
    }

    // MARK: Text

    private func beginText(at p: CGPoint) {
        let tv = NSTextView(frame: CGRect(x: p.x, y: p.y, width: 40, height: 20))
        tv.drawsBackground = false
        tv.isRichText = false
        tv.allowsUndo = true
        tv.font = Annotation.font(forWidth: Settings.lineWidth)
        tv.textColor = Settings.color
        tv.insertionPointColor = Settings.color
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.size = NSSize(width: 10_000, height: 10_000)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.delegate = self
        addSubview(tv, positioned: .below, relativeTo: drawBar)
        editor = tv
        // Centre the first line on the click.
        tv.setFrameOrigin(NSPoint(x: p.x, y: p.y - lineHeight(tv) / 2))
        fitEditor()
        window?.makeFirstResponder(tv)
    }

    private func lineHeight(_ tv: NSTextView) -> CGFloat {
        ("Ag" as NSString).size(withAttributes: [.font: tv.font!]).height
    }

    private func fitEditor() {
        guard let tv = editor else { return }
        let size = (tv.string as NSString).size(withAttributes: [.font: tv.font!])
        tv.setFrameSize(NSSize(width: max(size.width, 10) + 12, height: max(size.height, lineHeight(tv)) + 2))
    }

    func textDidChange(_ notification: Notification) { fitEditor() }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        commitText()
        return true
    }

    private func commitText() {
        guard let tv = editor else { return }
        editor = nil
        if !tv.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(Annotation(tool: .text, color: Settings.color, width: Settings.lineWidth,
                           points: [tv.frame.origin], text: tv.string))
        }
        tv.removeFromSuperview()
        window?.makeFirstResponder(self)
        refresh()
    }

    // MARK: Keyboard

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard flags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        return shortcut(event, shift: flags.contains(.shift))
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control),
           shortcut(event, shift: event.modifierFlags.contains(.shift)) { return }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53: session.end()                 // Esc
        case 36, 76: session.copy(self)        // Return / Enter
        case 123: nudge(-step, 0)
        case 124: nudge(step, 0)
        case 125: nudge(0, step)
        case 126: nudge(0, -step)
        default: break
        }
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        guard var r = selection else { return }
        r.origin.x = min(max(r.minX + dx, 0), bounds.maxX - r.width)
        r.origin.y = min(max(r.minY + dy, 0), bounds.maxY - r.height)
        selection = r
        refresh()
    }

    private func shortcut(_ event: NSEvent, shift: Bool) -> Bool {
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if let tv = editor {
            switch key {
            case "a": tv.selectAll(nil); return true
            case "v": tv.pasteAsPlainText(nil); return true
            case "c" where tv.selectedRange().length > 0: tv.copy(nil); return true
            case "x": tv.cut(nil); return true
            case "z": shift ? tv.undoManager?.redo() : tv.undoManager?.undo(); return true
            default: break
            }
        }
        switch key {
        case "c": session.copy(self)
        case "s": session.save(self)
        case "p": session.printImage(self)
        case "z": shift ? redo() : undo()
        case "x", "w": session.end()
        case "a":
            session.overlayDidStartSelecting(self)
            selection = bounds
            refresh()
        default: return false
        }
        return true
    }
}
