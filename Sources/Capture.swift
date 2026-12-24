import AppKit
import ScreenCaptureKit

struct ScreenShot {
    let screen: NSScreen
    let image: CGImage
}

enum Capture {
    /// Grabs every display concurrently at native pixel resolution.
    @MainActor
    static func allScreens() async throws -> [ScreenShot] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        var jobs: [(NSScreen, Task<CGImage, Error>)] = []
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[key] as? CGDirectDisplayID,
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            config.captureResolution = .best
            config.showsCursor = false
            config.colorSpaceName = CGColorSpace.sRGB
            jobs.append((screen, Task {
                try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            }))
        }
        var shots: [ScreenShot] = []
        for (screen, job) in jobs {
            shots.append(ScreenShot(screen: screen, image: try await job.value))
        }
        return shots
    }
}

enum Export {
    /// Crops `selection` (flipped points) and burns in the annotations.
    static func render(image: CGImage, viewSize: CGSize, selection: CGRect,
                       annotations: [Annotation], downscale: Bool) -> NSBitmapImageRep? {
        let scale = CGFloat(image.width) / viewSize.width
        let crop = CGRect(x: (selection.minX * scale).rounded(), y: (selection.minY * scale).rounded(),
                          width: (selection.width * scale).rounded(), height: (selection.height * scale).rounded())
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !crop.isEmpty, let cropped = image.cropping(to: crop) else { return nil }

        let outScale = downscale ? min(1, scale) : scale
        let ratio = outScale / scale
        let w = max(1, Int((crop.width * ratio).rounded())), h = max(1, Int((crop.height * ratio).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Match the overlay's top-left-origin coordinates.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: outScale, y: -outScale)
        ctx.translateBy(x: -crop.minX / scale, y: -crop.minY / scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let mosaic = Mosaic(image: image, size: viewSize)
        annotations.forEach { $0.draw(mosaic: mosaic) }
        NSGraphicsContext.restoreGraphicsState()

        guard let out = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: out)
        rep.size = NSSize(width: CGFloat(w) / outScale, height: CGFloat(h) / outScale) // keeps Retina DPI
        return rep
    }

    static func png(_ rep: NSBitmapImageRep) -> Data? { rep.representation(using: .png, properties: [:]) }
    static func jpeg(_ rep: NSBitmapImageRep) -> Data? {
        rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])
    }

    @discardableResult
    static func copy(_ rep: NSBitmapImageRep, to pasteboard: NSPasteboard = .general) -> Bool {
        let item = NSPasteboardItem()
        if let data = png(rep) { item.setData(data, forType: .png) }
        if let data = rep.tiffRepresentation { item.setData(data, forType: .tiff) }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    static func defaultName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screenshot " + f.string(from: Date())
    }
}
