import AppKit
import Carbon.HIToolbox
import ServiceManagement

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt // NSEvent.ModifierFlags
    var key: String

    static let standard = Shortcut(keyCode: 25, modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue, key: "9")

    var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }
    var label: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }
    var carbonModifiers: UInt32 {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        return UInt32(m)
    }

    /// Needs ⌘, ⌥ or ⌃ unless it is a function key (F13 is Print Screen on PC keyboards).
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let raw = event.characters(byApplyingModifiers: []) ?? ""
        guard let scalar = raw.unicodeScalars.first else { return nil }
        let names: [UInt16: String] = [49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        let f1 = UInt32(NSF1FunctionKey)
        let isFunction = (f1...f1 + 34).contains(scalar.value)
        guard isFunction || !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        keyCode = UInt32(event.keyCode)
        modifiers = flags.rawValue
        key = isFunction ? "F\(scalar.value - f1 + 1)" : names[event.keyCode] ?? raw.uppercased()
    }

    init(keyCode: UInt32, modifiers: UInt, key: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.key = key
    }
}

enum Settings {
    private static let d = UserDefaults.standard

    static var shortcut: Shortcut {
        get { d.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "shortcut") }
    }
    static var downscale: Bool {
        get { d.bool(forKey: "downscaleRetina") }
        set { d.set(newValue, forKey: "downscaleRetina") }
    }
    static var lineWidth: CGFloat {
        get { d.object(forKey: "lineWidth") == nil ? 3 : min(max(d.double(forKey: "lineWidth"), 1), 20) }
        set { d.set(Double(newValue), forKey: "lineWidth") }
    }
    static var color: NSColor {
        get {
            guard let c = d.array(forKey: "color") as? [Double], c.count == 3 else {
                return NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            }
            return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
        }
        set {
            guard let c = newValue.usingColorSpace(.sRGB) else { return }
            d.set([c.redComponent, c.greenComponent, c.blueComponent].map(Double.init), forKey: "color")
        }
    }
}

/// System-wide hotkey. Carbon's API is native on arm64 and needs no Accessibility permission.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private static var action: () -> Void = {}

    init(action: @escaping () -> Void) {
        Self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    @discardableResult
    func register(_ s: Shortcut) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x5052_5343), id: 1)
        return RegisterEventHotKey(s.keyCode, s.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

@MainActor
final class SettingsWindow: NSWindowController, NSWindowDelegate {
    private let hotKey: HotKey
    private let onChange: () -> Void
    private var monitor: Any?
    private let recorder = NSButton(title: "", target: nil, action: nil)
    private let login = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private let downscale = NSButton(checkboxWithTitle: "Downscale Retina screenshots to 1×", target: nil, action: nil)

    init(hotKey: HotKey, onChange: @escaping () -> Void) {
        self.hotKey = hotKey
        self.onChange = onChange
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "EdPrintScreen Settings"
        w.isReleasedWhenClosed = false
        super.init(window: w)
        w.delegate = self
        for (b, a) in [(recorder, #selector(record)), (login, #selector(toggleLogin)), (downscale, #selector(toggleDownscale))] {
            b.target = self
            b.action = a
        }
        recorder.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
        let row = NSStackView(views: [NSTextField(labelWithString: "Capture screenshot:"), recorder])
        let stack = NSStackView(views: [row, downscale, login])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        w.contentView = stack
        w.setContentSize(stack.fittingSize)
        w.center()
    }
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        stopRecording()
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        downscale.state = Settings.downscale ? .on : .off
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func record() {
        guard monitor == nil else { return stopRecording() }
        hotKey.unregister()
        recorder.title = "Type shortcut…"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { stopRecording(); return nil }
            guard let new = Shortcut(event: event) else { NSSound.beep(); return nil }
            if hotKey.register(new) { Settings.shortcut = new } else { NSSound.beep() }
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotKey.register(Settings.shortcut)
        recorder.title = Settings.shortcut.label
        onChange()
    }

    @objc private func toggleDownscale() { Settings.downscale = downscale.state == .on }

    @objc private func toggleLogin() {
        do {
            if login.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSAlert(error: error).runModal() }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    func windowDidResignKey(_ notification: Notification) { if monitor != nil { stopRecording() } }
    func windowWillClose(_ notification: Notification) { if monitor != nil { stopRecording() } }
}
