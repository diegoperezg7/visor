import SwiftData
import SwiftUI

/// Bandeja: lo que el usuario deja en el notch para usarlo despues.
struct ShelfView: View {
    let model: NotchViewModel
    let store: ItemStore

    @Query(
        filter: #Predicate<NotchItem> { $0.originRaw == "shelf" },
        sort: \NotchItem.createdAt, order: .reverse,
        animation: .spring(response: 0.3, dampingFraction: 0.8)
    )
    private var items: [NotchItem]

    var body: some View {
        ZStack {
            if items.isEmpty {
                DropHint(isTargeted: model.isDropTargeted) {
                    // El notch esta por encima de todo: se cierra para no tapar el dialogo.
                    model.close()
                    FileImporter.chooseFiles(into: store)
                }
                    .frame(height: NotchMetrics.cardRowHeight)
                    .padding(.horizontal, NotchContentView.margin)
            } else {
                ItemStrip(items: items, store: store, model: model, dragAll: dragAll)
                    .overlay {
                        if model.isDropTargeted {
                            DropHint(isTargeted: true, overlay: true)
                                .frame(height: NotchMetrics.cardRowHeight)
                                .padding(.horizontal, NotchContentView.margin)
                                .transition(.opacity)
                        }
                    }
            }
        }
        .animation(AppMotion.snappy, value: model.isDropTargeted)
    }

    private var fileCount: Int { items.filter { $0.kind != .text }.count }

    /// Con varios archivos, "Arrastrar todo" los saca todos.
    private var dragAll: ItemStrip.DragAll? {
        guard fileCount >= 2 else { return nil }
        return ItemStrip.DragAll(caption: String(localized: "\(fileCount) archivos")) { [store] in
            store.shelfFileURLs().map(DragEntry.cardFile)
        }
    }
}

/// Fila horizontal de tarjetas, comun a la bandeja y al historial.
struct ItemStrip: View {
    let items: [NotchItem]
    let store: ItemStore
    let model: NotchViewModel
    /// Tarjeta "Arrastrar todo" delante: en la bandeja con varios archivos y en el
    /// historial con varias tarjetas a la vista.
    struct DragAll {
        let caption: String
        let entries: () -> [DragEntry]
    }
    var dragAll: DragAll?
    /// Tarjeta elegida con el teclado (portapapeles).
    var highlightedID: UUID?

    private enum Entry: Identifiable {
        case all
        case item(NotchItem)

        var id: String {
            switch self {
            case .all: return "drag-all"
            case let .item(item): return item.id.uuidString
            }
        }
    }

    private var entries: [Entry] {
        // Con seleccion sale siempre: dice cuantas son y las arrastra.
        (dragAll != nil || !selectedItems.isEmpty ? [Entry.all] : []) + items.map(Entry.item)
    }

    var body: some View {
        let tab = model.tab
        Carousel(data: entries, savedPosition: model.scrollMemory[tab], onScroll: { model.scrollMemory[tab] = $0 }) { index, entry in
            switch entry {
            case .all:
                let selected = selectedItems
                DragAllCard(
                    caption: dragAll?.caption ?? "",
                    selected: selected.count,
                    entries: selected.isEmpty ? (dragAll?.entries ?? { [] }) : { selected.compactMap(store.dragEntry) },
                    onDragStart: model.beginDragOut,
                    onCopy: copySelection,
                    onClear: { withAnimation(AppMotion.snappy) { model.selection = [] } }
                )
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            case let .item(item):
                ItemCard(
                    item: item, store: store, index: index,
                    highlighted: item.id == highlightedID,
                    onCopied: {
                        // Copiar una que no esta elegida vacia la seleccion.
                        if !model.selection.contains(item.id) {
                            withAnimation(AppMotion.snappy) { model.selection = [] }
                        }
                        model.didCopy()
                    },
                    onDragStart: model.beginDragOut,
                    onPreviewChange: { model.isPreviewing = $0 },
                    selected: model.selection.contains(item.id),
                    onSelect: { range in select(item, range: range) },
                    group: model.selection.contains(item.id) ? selectedItems : []
                )
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .frame(height: NotchMetrics.cardRowHeight)
        .onChange(of: model.selectAllRequest) {
            withAnimation(AppMotion.snappy) { model.selection = Set(items.map(\.id)) }
        }
        .onChange(of: model.copyRequest) { copySelection() }
        // Lo que se borra o deja de verse sale de la seleccion.
        .onChange(of: items.map(\.id)) { _, ids in
            let visible = model.selection.intersection(ids)
            if visible != model.selection { model.selection = visible }
        }
    }

    /// ⌘C: copia las seleccionadas, como pulsar una de ellas.
    private func copySelection() {
        let selected = selectedItems
        guard !selected.isEmpty else { return }
        store.copyItems(selected)
        model.didCopy()
    }

    private func select(_ item: NotchItem, range: Bool) {
        withAnimation(AppMotion.snappy) {
            if range {
                model.extendSelection(to: item.id, in: items.map(\.id))
            } else {
                model.toggleSelection(item.id)
            }
        }
    }

    /// Las seleccionadas que siguen a la vista (el filtro o la busqueda pueden
    /// ocultar alguna), en su orden.
    private var selectedItems: [NotchItem] {
        items.filter { model.selection.contains($0.id) }
    }
}

/// Zona de soltar: velo azul con borde discontinuo; al arrastrar encima se enciende.
/// Esquinas de 16 pt: concentricas con las del panel (28 pt) a 16 pt de margen.
struct DropHint: View {
    let isTargeted: Bool
    var overlay = false
    /// Alternativa a arrastrar: abre el panel de elegir archivos.
    var onChoose: (() -> Void)?

    private static let corner: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        shape
            .fill(isTargeted ? AppColors.accentSoft : AppColors.accentWell)
            .background { if overlay { shape.fill(.regularMaterial) } }
            .overlay(
                shape.strokeBorder(
                    isTargeted ? AppColors.accent : AppColors.accentBorder,
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.25, dash: [6, 5])
                )
            )
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: isTargeted ? "arrow.down" : "tray.and.arrow.down.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppColors.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AppColors.accent))
                        .shadow(color: AppColors.accent.opacity(0.45), radius: 6, y: 2)
                        .contentTransition(.symbolEffect(.replace))
                        .scaleEffect(isTargeted && !AppMotion.reduceMotion ? 1.12 : 1)
                    VStack(spacing: 3) {
                        Text(isTargeted ? "Suelta para guardar" : "Arrastra aquí archivos, imágenes o texto")
                            .font(AppTypography.title)
                            .foregroundStyle(isTargeted ? AppColors.accent : AppColors.textPrimary)
                        Text("Se quedan a mano hasta que los saques")
                            .font(AppTypography.subtitle)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    if let onChoose, !isTargeted {
                        Button(action: onChoose) {
                            Text("o elige archivos…")
                                .font(AppTypography.bodyStrong)
                                .foregroundStyle(AppColors.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
            .animation(AppMotion.snappy, value: isTargeted)
    }
}
