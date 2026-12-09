import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Capturas de pantalla: las de la carpeta de capturas, la mas reciente primero.
/// Un clic selecciona; arriba se copian o se mandan a la Papelera las elegidas.
struct ScreenshotsView: View {
    let model: NotchViewModel
    let store: ItemStore
    @Bindable var library: ScreenshotLibrary

    @State private var copiedCount: Int?
    @State private var exportingComparison = false
    @Environment(SystemHUD.self) private var hud

    var body: some View {
        VStack(spacing: 0) {
            // Sin capturas y en otra carpeta que la de macOS: se ofrece usar esa.
            if library.folder == nil || (library.shots.isEmpty && !library.usesSystemFolder) {
                setup
            } else {
                toolbar
                    .padding(.horizontal, NotchContentView.margin)
                    .frame(height: NotchMetrics.searchRowHeight - 10)
                    .padding(.bottom, 10)
                if library.shots.isEmpty {
                    empty
                } else {
                    strip
                }
            }
        }
        .onAppear { library.reload() }
        .onChange(of: model.selectAllRequest) {
            withAnimation(AppMotion.snappy) { library.selectAll() }
        }
        .onChange(of: model.copyRequest) {
            let selected = library.selectedShots
            if !selected.isEmpty { copy(selected.map(\.url)) }
        }
    }

    // MARK: - Barra

    private var toolbar: some View {
        let selected = library.selectedShots
        let allSelected = !library.shots.isEmpty && selected.count == library.shots.count
        return HStack(spacing: 8) {
            Group {
                if let copiedCount {
                    Label(copiedCount == 1 ? String(localized: "1 copiada") : String(localized: "\(copiedCount) copiadas"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppColors.accent)
                } else if selected.isEmpty {
                    Text(library.shots.count == 1 ? String(localized: "1 captura") : String(localized: "\(library.shots.count) capturas"))
                        .foregroundStyle(AppColors.textSecondary)
                } else {
                    Text(selected.count == 1 ? String(localized: "1 seleccionada") : String(localized: "\(selected.count) seleccionadas"))
                        .foregroundStyle(AppColors.textPrimary)
                }
            }
            .font(AppTypography.bodyStrong)
            .contentTransition(.numericText())
            .frame(maxWidth: .infinity, alignment: .leading)

            if !library.shots.isEmpty {
                ToolbarButton(
                    title: allSelected ? "Quitar selección" : "Seleccionar todo",
                    icon: allSelected ? "circle.dashed" : "checkmark.circle"
                ) {
                    withAnimation(AppMotion.snappy) {
                        allSelected ? library.clearSelection() : library.selectAll()
                    }
                }
            }
            if selected.count == 2 {
                Button {
                    exportComparison()
                } label: {
                    Image(systemName: "rectangle.split.2x1")
                        .font(AppTypography.bodyStrong)
                        .foregroundStyle(AppColors.textPrimary)
                        .frame(width: 32, height: 28)
                        .modifier(ToolbarSurface(prominent: false, interactive: !exportingComparison))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(exportingComparison)
                .accessibilityLabel(Text("Exportar antes y después"))
                .help(Text("Exportar antes y después"))
            }
            ToolbarButton(title: "Copiar", icon: "doc.on.doc", prominent: true, disabled: selected.isEmpty) {
                copy(selected.map(\.url))
            }
            ToolbarButton(title: "A la Papelera", icon: "trash", disabled: selected.isEmpty) {
                withAnimation(AppMotion.snappy) { library.trash(selected.map(\.url)) }
            }
        }
        .animation(AppMotion.snappy, value: selected.count)
    }

    private func copy(_ urls: [URL]) {
        store.copyFiles(urls)
        withAnimation(AppMotion.snappy) { copiedCount = urls.count }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            withAnimation(AppMotion.snappy) { copiedCount = nil }
        }
        model.didCopy()
    }

    /// library.selectedShots uses the displayed order (newest first). Snapshot
    /// the pair before starting async work so another capture cannot change it.
    private func exportComparison() {
        let shots = library.selectedShots
        guard shots.count == 2, !exportingComparison else { return }
        let before = shots[1].url
        let after = shots[0].url
        let beforeLabel = String(localized: "Antes")
        let afterLabel = String(localized: "Después")
        exportingComparison = true
        Task { @MainActor in
            defer { exportingComparison = false }
            let png: Data
            do {
                png = try await Task.detached(priority: .userInitiated) {
                    try ScreenshotComparison.png(before: before, after: after, beforeLabel: beforeLabel, afterLabel: afterLabel)
                }.value
            } catch {
                showComparisonError(String(localized: "No se pudieron leer ambas capturas. Elige dos imágenes compatibles, no PDF."))
                return
            }
            let panel = NSSavePanel()
            panel.title = String(localized: "Exportar antes y después")
            panel.allowedContentTypes = [.png]
            panel.canCreateDirectories = true
            panel.directoryURL = .downloadsDirectory
            panel.nameFieldStringValue = String(localized: "Antes y después.png")
            panel.prompt = String(localized: "Guardar PNG")
            panel.message = String(localized: "La captura más antigua va a la izquierda. Se guarda un PNG; Visor no lo envía a nadie.")
            let preview = NSImageView(frame: NSRect(x: 0, y: 0, width: 420, height: 150))
            preview.image = NSImage(data: png)
            preview.imageScaling = .scaleProportionallyDown
            preview.setAccessibilityLabel(String(localized: "Vista previa de antes y después"))
            panel.accessoryView = preview
            NSApp.activate()
            guard await panel.begin() == .OK, let url = panel.url else { return }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try ScreenshotComparison.save(png, to: url)
                }.value
                hud.show(.notice(icon: "checkmark.circle.fill", text: String(localized: "Comparativa guardada")), for: 2)
            } catch {
                showComparisonError(String(localized: "No se pudo guardar el PNG. Usa otro nombre o elige una carpeta donde puedas escribir."))
            }
        }
    }

    private func showComparisonError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Exportar antes y después")
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }

    // MARK: - Tira

    private var strip: some View {
        // Capturas no recupera una posición antigua. Si cambia la primera, reconstruimos
        // la fila en el origen: SwiftUI no debe conservar una tarjeta anterior bajo el cursor.
        Carousel(data: library.shots) { _, shot in
            ScreenshotCard(
                shot: shot,
                selected: library.selection.contains(shot.url),
                // Clic marca o desmarca; ⇧clic, el rango desde la ultima marcada.
                onToggle: {
                    withAnimation(AppMotion.snappy) {
                        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
                        if flags.contains(.shift) { library.selectRange(to: shot) } else { library.toggle(shot) }
                    }
                },
                onCopy: { copy([shot.url]) },
                onTrash: { withAnimation(AppMotion.snappy) { library.trash([shot.url]) } },
                onDragStart: model.beginDragOut,
                onCompare: library.selection.count == 2 && library.selection.contains(shot.url) && !exportingComparison
                    ? exportComparison : nil,
                groupDrag: library.selection.contains(shot.url) && library.selection.count > 1
                    ? { library.selectedShots.map { DragEntry.file($0.url, preview: Thumbnails.cached(for: $0.url, size: ScreenshotCard.thumbnailSize)) } } : nil
            )
            .transition(.scale(scale: 0.85).combined(with: .opacity))
        }
        .id(library.shots.first?.id)
        .frame(height: NotchMetrics.cardRowHeight)
    }

    // MARK: - Estados vacios

    private var setup: some View {
        Placeholder(
            icon: "camera.viewfinder",
            title: "Tus capturas de pantalla, a mano",
            subtitle: "Visor las lee de la carpeta donde las guarda macOS: \(ScreenshotLibrary.systemFolder.lastPathComponent)",
            action: ("Usar esa carpeta", { library.useSystemFolder() })
        )
        .padding(.top, NotchMetrics.searchRowHeight)
    }

    private var empty: some View {
        Placeholder(
            icon: "camera.viewfinder",
            title: "Aún no hay capturas",
            subtitle: "Haz una con ⇧⌘4 y aparecerá aquí",
            action: nil
        )
    }
}

/// Recuadro de los estados vacios, con la misma forma que la zona de soltar.
private struct Placeholder: View {
    let icon: String
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let action: (LocalizedStringKey, () -> Void)?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        shape
            .fill(AppColors.accentWell)
            .overlay(shape.strokeBorder(AppColors.accentBorder, style: StrokeStyle(lineWidth: 1.25, dash: [6, 5])))
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppColors.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AppColors.accent))
                        .shadow(color: AppColors.accent.opacity(0.45), radius: 6, y: 2)
                    VStack(spacing: 3) {
                        Text(title)
                            .font(AppTypography.title)
                            .foregroundStyle(AppColors.textPrimary)
                        Text(subtitle)
                            .font(AppTypography.subtitle)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    if let action {
                        Button(action: action.1) {
                            Text(action.0)
                                .font(AppTypography.bodyStrong)
                                .foregroundStyle(AppColors.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
            .frame(height: NotchMetrics.cardRowHeight)
            .padding(.horizontal, NotchContentView.margin)
    }
}

/// Boton de cristal de la barra de capturas; el principal, en azul.
private struct ToolbarButton: View {
    let title: LocalizedStringKey
    let icon: String
    var prominent = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(AppTypography.bodyStrong)
                .foregroundStyle(prominent && !disabled ? AppColors.onAccent : AppColors.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .modifier(ToolbarSurface(prominent: prominent && !disabled, interactive: !disabled))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

/// El principal, capsula azul solida: un cristal tintado sobre el panel de cristal
/// pierde el color. Los demas, de cristal.
private struct ToolbarSurface: ViewModifier {
    let prominent: Bool
    let interactive: Bool

    func body(content: Content) -> some View {
        if prominent {
            content
                .background(Capsule().fill(AppColors.accent))
                .shadow(color: AppColors.accent.opacity(0.4), radius: 5, y: 1)
        } else {
            content.liquidGlass(in: Capsule(), interactive: interactive)
        }
    }
}

/// Tarjeta de una captura: la imagen y cuando se hizo. Un clic la selecciona, doble
/// clic la abre con Vista Rapida y se puede arrastrar a cualquier app; si esta
/// seleccionada junto con otras, salen todas.
private struct ScreenshotCard: View {
    let shot: ScreenshotLibrary.Shot
    let selected: Bool
    let onToggle: () -> Void
    let onCopy: () -> Void
    let onTrash: () -> Void
    let onDragStart: () -> Void
    var onCompare: (() -> Void)?
    var groupDrag: (() -> [DragEntry])?

    @State private var hovering = false
    @State private var thumbnail: NSImage?

    @Environment(SystemHUD.self) private var hud

    static let size = CGSize(width: 168, height: 120)
    /// La de la tarjeta; tambien la imagen al arrastrar varias.
    static let thumbnailSize = CGSize(width: 320, height: 200)
    private static let corner: CGFloat = 14

    /// OCR local (Vision) de la captura al portapapeles.
    private func copyText(_ url: URL) {
        Task {
            let text = try? await Task.detached(priority: .userInitiated) { try FileActions.recognizeText(in: url) }.value
            guard let text, !text.isEmpty else {
                return hud.show(.notice(icon: "text.viewfinder", text: String(localized: "No hay texto en la imagen")), for: 2)
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            hud.show(.notice(icon: "doc.on.clipboard.fill", text: String(localized: "Texto copiado")), for: 2)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                AppColors.previewWell
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .transition(.opacity)
                }
            }
            .frame(width: Self.size.width - 12, height: 82)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            AgeText(date: shot.date)
                .font(AppTypography.cardCaption)
                .foregroundStyle(AppColors.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, 3)
        }
        .padding(6)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .liquidGlass(in: shape)
        .overlay {
            if selected || hovering {
                shape.strokeBorder(AppColors.accent, lineWidth: selected ? 2 : 1.5)
            }
        }
        .overlay(alignment: .topLeading) { checkmark }
        .shadow(color: .black.opacity(hovering ? 0.22 : 0), radius: 8, y: 4)
        .scaleEffect(hovering && !AppMotion.reduceMotion ? 1.04 : 1)
        .contentShape(shape)
        .onHover { inside in withAnimation(AppMotion.snappy) { hovering = inside } }
        // Doble clic simultaneo: si fuera antes, el clic simple esperaria a descartarlo.
        .onTapGesture(perform: onToggle)
        .simultaneousGesture(TapGesture(count: 2).onEnded { QuickLookPresenter.shared.show(shot.url) })
        .onDrag {
            onDragStart()
            let provider = NSItemProvider(object: shot.url as NSURL)
            provider.suggestedName = shot.url.lastPathComponent
            return provider
        }
        // Con varias seleccionadas, el arrastre de AppKit las saca todas; el clic se
        // reenvia aqui (seleccionar, doble clic para Vista Rapida). Entre
        // `onDrag` y `contextMenu`: dentro de `onDrag`, SwiftUI se quedaba con el
        // arrastre; fuera de `contextMenu`, el clic derecho no encontraba el menu.
        .overlay {
            if let groupDrag {
                MultiDragSource(entries: groupDrag, onDragStart: onDragStart,
                                onHover: { inside in withAnimation(AppMotion.snappy) { hovering = inside } }) { event in
                    if event.clickCount == 2 { QuickLookPresenter.shared.show(shot.url) } else { onToggle() }
                }
            }
        }
        .contextMenu {
            Button("Copiar", systemImage: "doc.on.doc", action: onCopy)
            if let onCompare {
                Button("Exportar antes y después", systemImage: "rectangle.split.2x1", action: onCompare)
            }
            Button("Vista previa", systemImage: "eye") { QuickLookPresenter.shared.show(shot.url) }
            Button("Copiar texto de la imagen", systemImage: "text.viewfinder") { copyText(shot.url) }
            Button("Mostrar en Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([shot.url])
            }
            Divider()
            Button("A la Papelera", systemImage: "trash", role: .destructive, action: onTrash)
        }
        // Fuera de los gestos de la tarjeta: dentro, el clic seleccionaba la captura.
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: onTrash) {
                    Image(systemName: "trash")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppColors.textPrimary)
                        .frame(width: 22, height: 22)
                        .liquidGlass(in: Circle(), interactive: true)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(10)
                .help(Text("A la Papelera"))
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                // Sigue la esquina de la tarjeta, que crece un 4 % con el raton encima.
                .offset(x: AppMotion.reduceMotion ? 0 : Self.size.width * 0.02, y: AppMotion.reduceMotion ? 0 : -Self.size.height * 0.02)
                .onHover { if $0 { hovering = true } }
            }
        }
        .help(Text(verbatim: shot.url.lastPathComponent))
        .task(id: shot.url) {
            let image = await Thumbnails.image(for: shot.url, size: Self.thumbnailSize)
            withAnimation(.easeOut(duration: 0.2)) { thumbnail = image }
        }
    }

    @ViewBuilder
    private var checkmark: some View {
        if selected || hovering {
            Image(systemName: selected ? "checkmark" : "circle")
                .font(.system(size: selected ? 9 : 18, weight: .bold))
                .foregroundStyle(selected ? AppColors.onAccent : AppColors.textPrimary.opacity(0.8))
                .frame(width: 20, height: 20)
                .background { if selected { Circle().fill(AppColors.accent) } }
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .padding(10)
                .transition(.scale(scale: 0.5).combined(with: .opacity))
        }
    }
}
