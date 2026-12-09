import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Produces a standalone PNG from two selected captures. Only pixels and labels
/// are drawn; nothing from the sources' metadata is copied to the output.
enum ScreenshotComparison {
    enum Failure: Error { case unreadableImage, couldNotRender, existingFile }
    private static let maxDimension = 1_800
    private static let maxInputBytes = 128 * 1_024 * 1_024
    private static let maxInputPixels = 120_000_000

    static func png(before: URL, after: URL, beforeLabel: String, afterLabel: String) throws -> Data {
        guard before.isFileURL, after.isFileURL, before != after else { throw Failure.unreadableImage }
        let sources = try [before, after].map(load)
        let ratio = min(1, Double(maxDimension) / Double(sources.map(\.longestSide).max() ?? maxDimension))
        let images = try sources.map { input -> CGImage in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, Int((Double(input.longestSide) * ratio).rounded()))
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(input.source, 0, options as CFDictionary) else {
                throw Failure.unreadableImage
            }
            return image
        }

        let cellWidth = CGFloat(max(240, images.map(\.width).max() ?? 0))
        let cellHeight = CGFloat(max(80, images.map(\.height).max() ?? 0))
        let padding: CGFloat = 24
        let header: CGFloat = 46
        let width = Int(cellWidth * 2 + padding * 3)
        let height = Int(cellHeight + padding * 2 + header)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw Failure.couldNotRender
        }

        canvas.setFillColor(red: 0.075, green: 0.09, blue: 0.13, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, image) in images.enumerated() {
            let x = padding + CGFloat(index) * (cellWidth + padding)
            let cell = CGRect(x: x, y: padding, width: cellWidth, height: cellHeight)
            canvas.setFillColor(red: 0.15, green: 0.17, blue: 0.23, alpha: 1)
            canvas.fill(cell)
            let imageWidth = CGFloat(image.width)
            let imageHeight = CGFloat(image.height)
            canvas.draw(image, in: CGRect(
                x: cell.minX + ((cell.width - imageWidth) / 2).rounded(.down),
                y: cell.minY + ((cell.height - imageHeight) / 2).rounded(.down),
                width: imageWidth, height: imageHeight
            ))
            let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 24, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                    CGColor(red: 0.91, green: 0.93, blue: 0.99, alpha: 1)
            ]
            let label = NSAttributedString(string: index == 0 ? beforeLabel : afterLabel, attributes: attributes)
            canvas.textPosition = CGPoint(x: x, y: cell.maxY + 13)
            CTLineDraw(CTLineCreateWithAttributedString(label), canvas)
        }
        let data = NSMutableData()
        guard let image = canvas.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.couldNotRender
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.couldNotRender }
        return data as Data
    }

    /// The save panel authorizes the location, not overwriting any existing file.
    /// No source is ever opened for writing, even if a source path is chosen.
    static func save(_ png: Data, to destination: URL) throws {
        guard destination.isFileURL, !FileManager.default.fileExists(atPath: destination.path) else {
            throw Failure.existingFile
        }
        try png.write(to: destination, options: .withoutOverwriting)
    }

    private static func load(_ url: URL) throws -> (source: CGImageSource, longestSide: Int) {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0, size <= maxInputBytes,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source), type as String != UTType.pdf.identifier,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = props[kCGImagePropertyPixelHeight] as? Int, height > 0,
              width <= maxInputPixels / height else { throw Failure.unreadableImage }
        return (source, max(width, height))
    }
}
