import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A picture pasted, dropped or opened onto the canvas, at the top left.
struct ImageItem {
    let image: CGImage
    /// Where it sits, in points.
    let rect: CGRect
    /// The size of the page once it is placed.
    let pageSize: CGSize
    /// Opened as a new drawing: everything before it is wiped (but can be got back with undo).
    let replacesDrawing: Bool
}

/// Reads pictures from the clipboard, drags and files.
enum ImageImport {
    /// The biggest a picture gets, in points a side, to keep the canvas bitmap's memory bounded.
    static let maxSide: CGFloat = 8000

    private static let imageURLOptions: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true,
        .urlReadingContentsConformToTypes: [UTType.image.identifier],
    ]

    static func canRead(_ pb: NSPasteboard) -> Bool {
        pb.canReadObject(forClasses: [NSURL.self], options: imageURLOptions) || NSImage.canInit(with: pb)
    }

    /// An image file on the pasteboard first (Finder's Copy also puts the file's icon there, which
    /// mustn't win), then image data such as a screenshot.
    static func image(from pb: NSPasteboard) -> CGImage? {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: imageURLOptions) as? [URL] {
            for url in urls {
                if let img = load(url) { return img }
            }
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff, NSPasteboard.PasteboardType(UTType.jpeg.identifier)] {
            if let data = pb.data(forType: type), let img = decode(CGImageSourceCreateWithData(data as CFData, nil)) {
                return img
            }
        }
        return NSImage(pasteboard: pb)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    static func load(_ url: URL) -> CGImage? {
        decode(CGImageSourceCreateWithURL(url as CFURL, nil))
    }

    /// The first image at full size, turned upright if the file says it was taken on its side.
    private static func decode(_ source: CGImageSource?) -> CGImage? {
        guard let source, CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// One image pixel to one screen pixel, shrunk if needed to fit `maxSide`.
    static func pointSize(pixelWidth: Int, pixelHeight: Int, scale: CGFloat) -> CGSize {
        let s = scale > 0 ? scale : 1
        let w = CGFloat(pixelWidth) / s, h = CGFloat(pixelHeight) / s
        let shrink = min(1, maxSide / max(w, h, 1))
        return CGSize(width: (w * shrink).rounded(), height: (h * shrink).rounded())
    }
}

enum ImageRenderer {
    static func render(_ item: ImageItem, in ctx: CGContext) -> CGRect {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // The context is y-down, so flip about the rect's middle to keep the picture upright.
        ctx.translateBy(x: 0, y: item.rect.minY + item.rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.setBlendMode(.normal)
        ctx.draw(item.image, in: item.rect)
        return item.rect
    }
}
