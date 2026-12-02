import AppKit
import QuickLookThumbnailing

/// Vistas previas reales con Quick Look: la primera pagina de un PDF, el texto de
/// un documento, la propia imagen... Si Quick Look no puede, el icono del archivo.
enum Thumbnails {
    private static let cache = NSCache<NSString, NSImage>()

    private static func key(_ url: URL, _ size: CGSize) -> NSString {
        "\(url.path)#\(Int(size.width))x\(Int(size.height))" as NSString
    }

    /// La miniatura ya generada, sin esperar (para la imagen de un arrastre, que
    /// empieza al momento); nil si aun no se ha pedido.
    static func cached(for url: URL, size: CGSize) -> NSImage? {
        cache.object(forKey: key(url, size))
    }

    /// La de las tarjetas de la bandeja y del historial.
    static let cardSize = CGSize(width: 160, height: 120)

    static func image(for url: URL, size: CGSize = cardSize) async -> NSImage {
        let key = key(url, size)
        if let cached = cache.object(forKey: key) { return cached }

        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: size,
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .thumbnail
        )
        let image: NSImage
        if let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            image = thumbnail.nsImage
        } else {
            image = NSWorkspace.shared.icon(forFile: url.path)
        }
        cache.setObject(image, forKey: key)
        return image
    }
}
