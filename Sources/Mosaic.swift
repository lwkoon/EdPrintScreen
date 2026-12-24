import AppKit

/// Pixelated copies of one screenshot. Each cell is a flat average, so nothing finer than a cell is left in the output.
final class Mosaic {
    private let image: CGImage
    private let size: CGSize // In points
    private var cache: [Int: CGImage] = [:]

    init(image: CGImage, size: CGSize) {
        self.image = image
        self.size = size
    }

    static func cell(forWidth width: CGFloat) -> Int { Int((8 + width * 2).rounded()) }

    /// Fills `path` in the current flipped context. The grid is fixed to the screenshot, not to the path.
    func fill(_ path: NSBezierPath, cell: Int) {
        guard !path.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        guard let cells = cells(cell) else {
            NSColor.gray.setFill() // Never leave the area readable.
            path.fill()
            return
        }
        ctx.saveGState()
        path.addClip()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cells, in: CGRect(origin: .zero, size: size))
        ctx.restoreGState()
    }

    /// The whole screenshot shrunk to one pixel per cell.
    private func cells(_ cell: Int) -> CGImage? {
        if let hit = cache[cell] { return hit }
        let w = max(1, Int((size.width / CGFloat(cell)).rounded())), h = max(1, Int((size.height / CGFloat(cell)).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        cache[cell] = ctx.makeImage()
        return cache[cell]
    }
}
