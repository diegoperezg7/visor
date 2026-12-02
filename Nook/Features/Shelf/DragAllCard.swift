import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Primera tarjeta de la bandeja cuando hay varios archivos: al arrastrarla salen
/// todos a la vez (a un correo, un chat o una carpeta).
struct DragAllCard: View {
    let count: Int
    let urls: () -> [URL]
    let onDragStart: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(AppColors.accent)
            VStack(spacing: 2) {
                Text("Arrastrar todo")
                    .font(AppTypography.cardTitle)
                    .foregroundStyle(AppColors.textPrimary)
                Text("\(count) archivos")
                    .font(AppTypography.cardCaption)
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
        .frame(width: ItemCard.size.width, height: ItemCard.size.height)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(hovering ? AppColors.accent : AppColors.accentBorder,
                              style: StrokeStyle(lineWidth: hovering ? 1.5 : 1, dash: [5, 4]))
        }
        .scaleEffect(hovering && !AppMotion.reduceMotion ? 1.045 : 1)
        .overlay { MultiDragSource(urls: urls, onDragStart: onDragStart) }
        .onHover { inside in withAnimation(AppMotion.snappy) { hovering = inside } }
        .help(Text("Arrastra para sacar todos los archivos de la bandeja"))
    }
}

/// Lo que viaja en un arrastre de varios: el contenido y su imagen bajo el cursor.
struct DragEntry {
    let writer: NSPasteboardWriting
    let icon: NSImage
    /// Tamaño de la imagen: el icono, cuadrado; una miniatura, con su proporcion.
    var size = CGSize(width: 48, height: 48)

    /// Lado mayor de una miniatura arrastrada.
    static let previewSide: CGFloat = 96

    static func file(_ url: URL) -> DragEntry {
        DragEntry(writer: url as NSURL, icon: NSWorkspace.shared.icon(forFile: url.path))
    }

    /// Con la miniatura si ya esta hecha; si no (una captura que aun no se ha visto
    /// en la fila), el icono del archivo.
    static func file(_ url: URL, preview: NSImage?) -> DragEntry {
        guard let preview, preview.size.width > 0, preview.size.height > 0 else { return file(url) }
        let scale = previewSide / max(preview.size.width, preview.size.height)
        return DragEntry(writer: url as NSURL, icon: preview,
                         size: CGSize(width: (preview.size.width * scale).rounded(), height: (preview.size.height * scale).rounded()))
    }

    static func text(_ text: String) -> DragEntry {
        DragEntry(writer: text as NSString, icon: NSWorkspace.shared.icon(for: .plainText))
    }
}

/// SwiftUI solo arrastra un elemento por gesto: esta vista empieza una sesion de
/// arrastre de AppKit con un elemento por archivo o texto.
///
/// Encima de una tarjeta se queda con el clic izquierdo, asi que lo devuelve en
/// `onClick` (con su numero de clics); el clic derecho o con Control la atraviesa y
/// llega al menu contextual de la tarjeta.
struct MultiDragSource: NSViewRepresentable {
    let entries: () -> [DragEntry]
    let onDragStart: () -> Void
    var onClick: ((NSEvent) -> Void)?
    /// Encima de una tarjeta tapa su `onHover`: avisa ella de cuando entra y sale el raton.
    var onHover: ((Bool) -> Void)?

    init(urls: @escaping () -> [URL], onDragStart: @escaping () -> Void) {
        entries = { urls().map(DragEntry.file) }
        self.onDragStart = onDragStart
    }

    init(entries: @escaping () -> [DragEntry], onDragStart: @escaping () -> Void,
         onHover: ((Bool) -> Void)? = nil, onClick: ((NSEvent) -> Void)? = nil) {
        self.entries = entries
        self.onDragStart = onDragStart
        self.onHover = onHover
        self.onClick = onClick
    }

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: DragView, context: Context) {
        view.entries = entries
        view.onDragStart = onDragStart
        view.onClick = onClick
        view.onHover = onHover
    }

    final class DragView: NSView, NSDraggingSource {
        var entries: () -> [DragEntry] = { [] }
        var onDragStart: () -> Void = {}
        var onClick: ((NSEvent) -> Void)?
        var onHover: ((Bool) -> Void)?
        private var downEvent: NSEvent?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            if let event = NSApp.currentEvent,
               event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
                return nil
            }
            return super.hitTest(point)
        }

        override func mouseDown(with event: NSEvent) { downEvent = event }

        override func mouseUp(with event: NSEvent) {
            guard downEvent != nil else { return }
            downEvent = nil
            onClick?(event)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down = downEvent else { return }
            downEvent = nil
            let entries = entries()
            guard !entries.isEmpty else { return }
            let start = convert(down.locationInWindow, from: nil)
            let items = entries.enumerated().map { index, entry -> NSDraggingItem in
                let item = NSDraggingItem(pasteboardWriter: entry.writer)
                let offset = CGFloat(min(index, 4)) * 6
                let size = entry.size
                item.setDraggingFrame(NSRect(x: start.x - size.width / 2 + offset, y: start.y - size.height / 2 - offset, width: size.width, height: size.height), contents: entry.icon)
                return item
            }
            onDragStart()
            beginDraggingSession(with: items, event: down, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .copy
        }
    }
}
