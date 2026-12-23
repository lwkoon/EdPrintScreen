import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let takeItem = NSMenuItem(title: "Take Screenshot", action: #selector(takeFromMenu), keyEquivalent: "")
    private var hotKey: HotKey!
    private var settings: SettingsWindow!
    private var session: CaptureSession?
    private var capturing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editMenu()
        hotKey = HotKey { [weak self] in self?.take() }
        settings = SettingsWindow(hotKey: hotKey) { [weak self] in self?.updateMenu() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "EdPrintScreen")
        let menu = NSMenu()
        menu.addItem(takeItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "About EdPrintScreen", action: #selector(about), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit EdPrintScreen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
        statusItem.menu = menu

        if !hotKey.register(Settings.shortcut) {
            alert("Shortcut unavailable", "\(Settings.shortcut.label) could not be registered. Choose another in Settings.")
        }
        updateMenu()
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if session == nil { settings.present() }
        return false
    }

    private func updateMenu() { takeItem.title = "Take Screenshot   \(Settings.shortcut.label)" }

    @objc private func takeFromMenu() {
        // Give the menu time to fade so it is not in the picture.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.take() }
    }

    private func take() {
        guard session == nil, !capturing, NSApp.modalWindow == nil else { return }
        guard CGPreflightScreenCaptureAccess() else { return askForPermission() }
        capturing = true
        Task { [weak self] in
            guard let self else { return }
            defer { capturing = false }
            do {
                let shots = try await Capture.allScreens()
                guard !shots.isEmpty else { throw CocoaError(.featureUnsupported) }
                let s = CaptureSession(shots: shots) { [weak self] in self?.session = nil }
                session = s
                s.show()
            } catch {
                alert("Could not capture the screen", error.localizedDescription)
            }
        }
    }

    private func askForPermission() {
        CGRequestScreenCaptureAccess()
        let a = NSAlert()
        a.messageText = "EdPrintScreen needs Screen Recording permission"
        a.informativeText = "Turn on EdPrintScreen under Privacy & Security → Screen & System Audio Recording, then quit and reopen it."
        a.addButton(withTitle: "Open System Settings")
        a.addButton(withTitle: "Cancel")
        NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate()
        a.runModal()
    }

    @objc private func openSettings() { settings.present() }
    @objc private func about() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// Never visible, but gives the save dialog's name field its ⌘X/C/V/A.
    private static func editMenu() -> NSMenu {
        let main = NSMenu(), edit = NSMenu(title: "Edit")
        main.addItem(NSMenuItem())
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        return main
    }
}
