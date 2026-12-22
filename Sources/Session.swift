import AppKit
import UniformTypeIdentifiers

/// One capture, from hotkey to copy/save/cancel, across all displays.
@MainActor
final class CaptureSession: NSObject, NSSharingServicePickerDelegate {
    private var windows: [OverlayWindow] = []
    private weak var colorTarget: OverlayView?
    private let previousApp = NSWorkspace.shared.frontmostApplication
    private let onEnd: () -> Void
    private var ended = false

    init(shots: [ScreenShot], onEnd: @escaping () -> Void) {
        self.onEnd = onEnd
        super.init()
        windows = shots.map { OverlayWindow(shot: $0, session: self) }
        NotificationCenter.default.addObserver(self, selector: #selector(end),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    var overlays: [OverlayView] { windows.map(\.overlay) }
    var hasSelection: Bool { overlays.contains { $0.selection != nil } }

    func show() {
        windows.forEach { $0.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        let active = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        active?.makeKeyAndOrderFront(nil)
        active?.makeFirstResponder(active?.overlay)
        NSCursor.crosshair.set()
    }

    @objc func end() {
        guard !ended else { return }
        ended = true
        NotificationCenter.default.removeObserver(self)
        closeColorPanel()
        windows.forEach { $0.close() }
        windows = []
        NSCursor.arrow.set()
        onEnd()
    }

    func overlayDidStartSelecting(_ view: OverlayView) {
        overlays.filter { $0 !== view }.forEach { $0.clearSelection() }
    }

    // MARK: Colour

    func showColorPanel(for view: OverlayView) {
        colorTarget = view
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = Settings.color
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.orderFrontRegardless()
    }

    @objc private func colorChanged(_ panel: NSColorPanel) {
        Settings.color = panel.color
        colorTarget?.setColor(panel.color)
    }

    private func closeColorPanel() {
        guard NSColorPanel.sharedColorPanelExists else { return }
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.orderOut(nil)
    }

    // MARK: Actions

    func copy(_ view: OverlayView) {
        guard let rep = view.render() else { return }
        if Export.copy(rep) { end() } else { NSSound.beep() }
    }

    /// There is no public API that takes an image directly, so the picture goes via the clipboard.
    func search(_ view: OverlayView) {
        guard let rep = view.render(), Export.copy(rep) else { return }
        end()
        NSWorkspace.shared.open(URL(string: "https://images.google.com/")!)
    }

    func save(_ view: OverlayView) {
        guard let rep = view.render() else { return }
        suspend()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.showsContentTypes = true
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = Export.defaultName()
        guard panel.runModal() == .OK, let url = panel.url else { return resume(view) }
        do {
            let isJPEG = UTType(filenameExtension: url.pathExtension)?.conforms(to: .jpeg) ?? false
            guard let data = isJPEG ? Export.jpeg(rep) : Export.png(rep) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
            finish()
        } catch {
            NSAlert(error: error).runModal()
            resume(view)
        }
    }

    func printImage(_ view: OverlayView) {
        guard let rep = view.render() else { return }
        suspend()
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = rep.size.width > rep.size.height ? .landscape : .portrait
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: rep.size))
        imageView.image = image
        let op = NSPrintOperation(view: imageView, printInfo: info)
        op.jobTitle = Export.defaultName()
        op.run() ? finish() : resume(view)
    }

    func share(_ view: OverlayView) {
        guard let rep = view.render(), let data = Export.png(rep) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Export.defaultName() + ".png")
        do { try data.write(to: url, options: .atomic) } catch { NSSound.beep(); return }
        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = self
        picker.show(relativeTo: view.shareButton.bounds, of: view.shareButton, preferredEdge: .maxY)
    }

    nonisolated func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        MainActor.assumeIsolated {
            guard service != nil else { return }
            NSApp.activate()
            // Let the service launch before its anchor window goes away.
            DispatchQueue.main.async { self.end() }
        }
    }

    /// Hide the overlay while a system dialog is up; bring it back if the dialog is cancelled.
    private func suspend() {
        closeColorPanel()
        windows.forEach { $0.orderOut(nil) }
        NSCursor.arrow.set()
        NSApp.activate()
    }

    private func resume(_ view: OverlayView) {
        guard !ended else { return }
        windows.forEach { $0.orderFrontRegardless() }
        view.window?.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
    }

    private func finish() {
        end()
        previousApp?.activate()
    }
}
