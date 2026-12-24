// Drives the real overlay with synthetic images and events. Run through ./test.sh
import AppKit

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }

func testImage(_ size: CGSize, scale: CGFloat) -> CGImage {
    let w = Int(size.width * scale), h = Int(size.height * scale)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Top half green, bottom half blue: exposes any vertical flip.
    c.setFillColor(CGColor(srgbRed: 0, green: 0.8, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: h / 2, width: w, height: h - h / 2))
    c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0.8, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))
    return c.makeImage()!
}
func pixel(_ r: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
    let c = r.colorAt(x: x, y: y)!
    return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
}
func near(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 6 } }

@MainActor func run() async {
    let green = [0, 204, 0], blue = [0, 0, 204], red = [255, 0, 0]
    Settings.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1); Settings.lineWidth = 4; Settings.downscale = false

    // Export
    let img = testImage(CGSize(width: 400, height: 300), scale: 2)
    let sel = CGRect(x: 100, y: 100, width: 200, height: 100)
    let rect = Annotation(tool: .rectangle, color: Settings.color, width: 4, points: [CGPoint(x: 120, y: 110), CGPoint(x: 200, y: 130)])
    let rep = Export.render(image: img, viewSize: CGSize(width: 400, height: 300), selection: sel, annotations: [rect], downscale: false)!
    check(rep.pixelsWide == 400 && rep.pixelsHigh == 200, "native Retina pixels")
    check(rep.size == NSSize(width: 200, height: 100), "point size keeps DPI")
    check(near(pixel(rep, 10, 10), green) && near(pixel(rep, 10, 190), blue), "crop is upright")
    check(near(pixel(rep, 100, 20), red), "annotation lands where drawn")
    let small = Export.render(image: img, viewSize: CGSize(width: 400, height: 300), selection: sel, annotations: [rect], downscale: true)!
    check(small.pixelsWide == 200 && near(pixel(small, 50, 10), red), "downscale to 1x")

    // Mosaic: 1-pixel black and white stripes must average to flat grey inside the shape and survive outside it.
    let stripes = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    stripes.setFillColor(CGColor(gray: 1, alpha: 1)); stripes.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
    stripes.setFillColor(CGColor(gray: 0, alpha: 1))
    for x in stride(from: 0, to: 800, by: 2) { stripes.fill(CGRect(x: x, y: 0, width: 1, height: 600)) }
    func mosaic(_ tool: Tool, _ source: CGImage, downscale: Bool = false) -> NSBitmapImageRep {
        let a = Annotation(tool: tool, color: Settings.color, width: 4, points: [CGPoint(x: 120, y: 110), CGPoint(x: 200, y: 190)])
        return Export.render(image: source, viewSize: CGSize(width: 400, height: 300), selection: sel, annotations: [a], downscale: downscale)!
    }
    func contrast(_ r: NSBitmapImageRep, _ x: Int, _ y: Int) -> Int { // Between neighbouring pixels
        (0..<6).map { abs(pixel(r, x + $0, y)[0] - pixel(r, x + $0 + 1, y)[0]) }.max()!
    }
    let box = mosaic(.mosaicRectangle, stripes.makeImage()!), oval = mosaic(.mosaicEllipse, stripes.makeImage()!)
    let grey = stride(from: 44, to: 190, by: 5).flatMap { x in stride(from: 24, to: 176, by: 5).map { contrast(box, x, $0) } }.max()!
    check(grey < 40, "mosaic rectangle hides detail everywhere inside")
    check(contrast(box, 20, 100) > 200 && contrast(box, 210, 100) > 200, "mosaic leaves the rest alone")
    check(contrast(oval, 120, 100) < 40 && contrast(oval, 42, 24) > 200, "mosaic ellipse covers only the ellipse")
    let upright = mosaic(.mosaicRectangle, img)
    check(near(pixel(upright, 100, 40), green) && near(pixel(upright, 100, 160), blue), "mosaic is upright and in place")
    check(near(pixel(mosaic(.mosaicRectangle, img, downscale: true), 50, 20), green), "mosaic downscales")
    check(Export.png(rep)?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]), "PNG encodes")
    check(Export.jpeg(rep)?.prefix(2) == Data([0xFF, 0xD8]), "JPEG encodes")
    let pb = NSPasteboard(name: .init("printscreen.test"))
    check(Export.copy(rep, to: pb) && NSImage(pasteboard: pb)?.size == NSSize(width: 200, height: 100), "clipboard round trip")
    pb.releaseGlobally()
    check(Shortcut.standard.label == "⇧⌘9" && Shortcut.standard.carbonModifiers == 0x300, "shortcut mapping")

    check(UIScale.factor(for: CGSize(width: 1920, height: 1080)) == 1 && UIScale.factor(for: CGSize(width: 2560, height: 1440)) == 1.25
          && UIScale.factor(for: CGSize(width: 3840, height: 2160)) == 2, "controls scale with the display")

    // Overlay on the real displays
    var ended = false
    let shots = NSScreen.screens.map { ScreenShot(screen: $0, image: testImage($0.frame.size, scale: $0.backingScaleFactor)) }
    let session = CaptureSession(shots: shots) { ended = true }
    session.show()
    let view = session.overlays[0], win = view.window!
    func mouse(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ f: NSEvent.ModifierFlags = []) {
        win.sendEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: view.bounds.height - y), modifierFlags: f, timestamp: 0,
                                         windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    func dragTo(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ f: NSEvent.ModifierFlags = []) {
        mouse(.leftMouseDown, a.0, a.1, f)
        for i in 1...8 { let t = CGFloat(i) / 8; mouse(.leftMouseDragged, a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, f) }
        mouse(.leftMouseUp, b.0, b.1, f)
    }
    func key(_ s: String, _ code: UInt16, _ f: NSEvent.ModifierFlags = []) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: win.windowNumber,
                                 context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!
        if !(f.contains(.command) && win.performKeyEquivalent(with: e)) { win.sendEvent(e) }
    }
    func buttons(_ v: NSView) -> [ToolButton] { v.subviews.flatMap { ($0 as? ToolButton).map { [$0] } ?? buttons($0) } }
    func press(_ tip: String) { buttons(view).first { $0.toolTip!.hasPrefix(tip) }!.performClick(nil) }

    let h = view.bounds.height, top = (h / 2 - 200).rounded()
    dragTo((300, top), (800, top + 300))
    check(view.selection == CGRect(x: 300, y: top, width: 500, height: 300), "drag selects")
    dragTo((800, top + 300), (900, top + 400))
    check(view.selection == CGRect(x: 300, y: top, width: 600, height: 400), "corner handle resizes")
    dragTo((500, top + 100), (520, top + 100))
    check(view.selection?.minX == 320, "drag inside moves")
    key("", 123); check(view.selection?.minX == 319, "arrow key nudges"); key("", 124)

    for (i, tip) in ["Pen", "Line", "Arrow", "Rectangle", "Ellipse", "Marker"].enumerated() {
        press(tip)
        let x = 340 + CGFloat(i) * 90
        dragTo((x, top + 60), (x + 60, top + 130))
    }
    check(view.annotations.map(\.tool) == [.pen, .line, .arrow, .rectangle, .ellipse, .marker], "all shape tools draw")
    key("z", 6, .command); check(view.annotations.count == 5, "undo")
    key("z", 6, [.command, .shift]); check(view.annotations.count == 6, "redo")
    press("Line"); dragTo((400, top + 250), (600, top + 262), .shift)
    check(view.annotations.last!.points[1].y == top + 250, "shift keeps a line level")
    for (i, tip) in ["Mosaic rectangle", "Mosaic ellipse"].enumerated() {
        press(tip)
        let x = 640 + CGFloat(i) * 120 // Across the green and blue boundary
        dragTo((x, top + 150), (x + 100, top + 260))
    }
    check(view.annotations.suffix(2).map(\.tool) == [.mosaicRectangle, .mosaicEllipse], "mosaic tools draw")
    press("Text"); mouse(.leftMouseDown, 360, top + 320); mouse(.leftMouseUp, 360, top + 320)
    (win.firstResponder as? NSTextView)?.insertText("Hello M5", replacementRange: NSRange(location: NSNotFound, length: 0))
    try? await Task.sleep(for: .milliseconds(300))
    if CommandLine.arguments.count > 1 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(win.windowNumber)", CommandLine.arguments[1]]
        try? p.run(); p.waitUntilExit()
    }
    let out = view.render()
    check(view.annotations.last?.text == "Hello M5", "text commits")
    check(out.map { $0.size == NSSize(width: 600, height: 400) } ?? false, "overlay renders selection")
    if CommandLine.arguments.count > 2, let out { try? Export.png(out)!.write(to: URL(fileURLWithPath: CommandLine.arguments[2])) }
    mouse(.leftMouseDown, 20, 20); mouse(.leftMouseUp, 20, 20)
    check(view.annotations.count == 10, "outside click keeps drawings")
    if session.overlays.count > 1 {
        session.overlayDidStartSelecting(session.overlays[1])
        check(view.selection == nil, "selecting on another display clears this one")
    }
    key("\u{1b}", 53); check(ended && !win.isVisible, "Esc closes")

    // Icons as shown on each display: 1x displays used to lose the rectangle's top and bottom strokes.
    // Only a picture of the live window shows this; off-screen rendering does not.
    if CGPreflightScreenCaptureAccess() {
        let icons = CaptureSession(shots: shots) {}
        icons.show()
        for v in icons.overlays {
            let w = v.window!
            w.makeKey()
            let all = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: w.windowNumber,
                                       context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!
            _ = w.performKeyEquivalent(with: all)
            try? await Task.sleep(for: .milliseconds(300))
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("printscreen-test-\(w.windowNumber).png")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(w.windowNumber)", file.path]
            try? p.run(); p.waitUntilExit()
            let name = "rectangle icon is whole at \(Int(v.bounds.width))x\(Int(v.bounds.height)) @\(Int(w.backingScaleFactor))x"
            guard let data = try? Data(contentsOf: file), let r = NSBitmapImageRep(data: data) else { check(false, name); continue }
            try? FileManager.default.removeItem(at: file)
            let b = buttons(v).first { $0.toolTip == "Rectangle" }!, f = b.convert(b.bounds, to: v)
            let k = CGFloat(r.pixelsWide) / v.bounds.width
            func light(_ y: CGFloat) -> CGFloat { r.colorAt(x: Int(f.midX * k), y: Int(y * k))!.usingColorSpace(.deviceGray)!.whiteComponent }
            let back = light(f.minY + 3)
            func stroke(_ from: CGFloat, _ to: CGFloat) -> Bool {
                stride(from: from, to: to, by: 1 / k).contains { abs(light($0) - back) > 0.25 }
            }
            check(stroke(f.minY + 3, f.midY - 2) && stroke(f.midY + 2, f.maxY - 3), name)
        }
        icons.end()
    } else { print("skip  icons on screen: this terminal has no Screen Recording permission") }

    // Real capture: sizes and timing only, never written anywhere.
    if CGPreflightScreenCaptureAccess() {
        for _ in 1...3 {
            let t = ContinuousClock.now
            let real = (try? await Capture.allScreens()) ?? []
            print("     captured", real.map { "\($0.image.width)x\($0.image.height)" }, "in", ContinuousClock.now - t)
            check(real.count == NSScreen.screens.count, "captures every display")
        }
    } else { print("skip  real capture: this terminal has no Screen Recording permission") }
    print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    Task { @MainActor in await run() }
    Task.detached { try? await Task.sleep(for: .seconds(40)); print("TIMEOUT"); exit(2) }
    NSApplication.shared.run()
}
