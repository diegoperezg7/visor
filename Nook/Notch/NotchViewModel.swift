import AppKit
import SwiftUI

@Observable
@MainActor
final class NotchViewModel {
    enum Tab: Hashable {
        case shelf, clipboard, screenshots, calendar, agents, mail
        /// Secciones de lo que esta en marcha, que abre su boton de la cabecera (como
        /// la vista ampliada de una Live Activity): la llamada y la musica. El reloj y
        /// la bateria de los auriculares son desplegables pequeños.
        case call, music

        /// El historial, las capturas y los agentes tienen una fila de herramientas sobre las tarjetas.
        var hasToolbar: Bool { [.clipboard, .screenshots, .calendar, .agents, .mail].contains(self) }
        /// Lo que cada pestaña necesita por encima de la fila de tarjetas: el correo,
        /// para leer el mensaje; el reloj, para la rueda del temporizador.
        var extraHeight: CGFloat {
            switch self {
            case .mail: NotchMetrics.readerExtra
            // Una fila (llamada, musica): mas baja que la de tarjetas.
            case .call, .music: -NotchMetrics.activityRowSaving
            default: 0
            }
        }
    }

    enum OpenReason {
        /// Se cierra al sacar el raton.
        case hover, drag
        /// Se cierra con Escape, al pulsar fuera o al copiar.
        case hotKey
        /// Solo para capturas en Debug: no se cierra solo.
        case pinned
    }

    var metrics: NotchMetrics
    /// Abierto a efectos de logica (zonas de raton, contenido visible).
    private(set) var isOpen = false
    /// La forma crece desde el notch, en ancho y alto a la vez.
    private(set) var expandedWidth = false
    private(set) var expandedHeight = false
    /// Recogiendose: hasta que termina, el aviso de lo que esta en marcha no vuelve
    /// (si no, la forma se desplaza a un lado mientras encoge).
    private(set) var isCollapsing = false
    var tab: Tab = .shelf {
        didSet { if tab != oldValue { selection = [] } }
    }
    /// Tarjetas de la bandeja o del historial elegidas con ⌘clic o ⇧clic: se
    /// arrastran y se copian juntas. Se vacia al cambiar de seccion o al cerrar.
    var selection: Set<UUID> = [] {
        didSet { if selection.isEmpty { selectionAnchor = nil } }
    }
    /// Ultima tarjeta marcada: el ⇧clic elige desde ella.
    @ObservationIgnored private(set) var selectionAnchor: UUID?
    private(set) var openReason: OpenReason = .hover
    var isDropTargeted = false
    /// Raton sobre el notch cerrado, antes de abrirse: se asoma un poco.
    var isPeeking = false
    var searchText = ""
    /// Cada incremento pide foco para el buscador.
    private(set) var searchFocusRequest = 0
    var clipboardAccess = ClipboardAccess.current
    /// Hay un arrastre que sale del panel: cerrarlo ahora retiraria la tarjeta de
    /// origen y el sistema cancelaria el arrastre.
    @ObservationIgnored var isDraggingOut = false
    /// Vista previa grande de una tarjeta abierta (es otra ventana: el cursor sale
    /// del panel y no por eso hay que cerrarlo).
    @ObservationIgnored var isPreviewing = false {
        didSet { if !isPreviewing, oldValue { onPreviewEnded?() } }
    }
    @ObservationIgnored var onPreviewEnded: (() -> Void)?

    @ObservationIgnored var onDidClose: (() -> Void)?
    @ObservationIgnored var onDropTargetChanged: ((Bool) -> Void)?
    @ObservationIgnored var onDragOutStarted: (() -> Void)?
    @ObservationIgnored var onOpenSettings: (() -> Void)?
    @ObservationIgnored var onCheckForUpdates: (() -> Void)?
    @ObservationIgnored private var closeToken = 0

    init(metrics: NotchMetrics) {
        self.metrics = metrics
    }

    func open(reason: OpenReason, tab: Tab? = nil) {
        if let tab {
            withAnimation(isOpen ? AppMotion.snappy : nil) { self.tab = tab }
        }
        openReason = reason
        if reason == .hotKey { searchFocusRequest += 1 }
        guard !isOpen else { return }
        closeToken += 1
        isPeeking = false
        isCollapsing = false
        withAnimation(AppMotion.open) {
            isOpen = true
            expandedWidth = true
            expandedHeight = true
        }
    }

    /// Zona del panel visible, segun la pestaña (la bandeja es mas baja).
    var openHotRect: CGRect {
        metrics.openHotRect(searchRow: tab.hasToolbar, extra: tab.extraHeight)
    }

    /// Zona del notch cerrado que lo abre.
    var closedHotRect: CGRect { metrics.closedHotRect }

    func close() {
        guard isOpen else { return }
        if tab != .call, tab != .music { lastTab = tab }
        selection = []
        closeToken += 1
        let token = closeToken
        isOpen = false
        isCollapsing = true
        withAnimation(AppMotion.close) {
            expandedWidth = false
            expandedHeight = false
        } completion: { [weak self] in
            guard let self, !self.isOpen, token == self.closeToken else { return }
            self.isCollapsing = false
            self.searchText = ""
            self.onDidClose?()
        }
    }

    /// Tras copiar un elemento: con el atajo el usuario quiere volver a pegar ya.
    /// Elegido algo del historial abierto con el atajo: se cierra y, al volver a la
    /// app anterior, se pega (ver NotchController.didClose).
    @ObservationIgnored var pasteOnClose = false

    func didCopy() {
        if openReason == .hotKey {
            pasteOnClose = true
            close()
        }
    }

    /// Seccion desde la que se arrastro algo fuera: al volver con el raton se abre
    /// ahi, no en la de lo que este sonando o del ultimo aviso.
    @ObservationIgnored var resumeTab: Tab?
    /// Ultima seccion en la que estuvo el panel al cerrarse (sin contar la llamada ni
    /// la musica, que se abren solas mientras duran): al volver se abre ahi.
    @ObservationIgnored private(set) var lastTab: Tab?

    /// Seccion al abrir con el raton; nil deja la que hay. Por orden:
    /// - con un arrastre en curso, la bandeja, que es donde se suelta;
    /// - si se arrastro algo fuera, la seccion de la que salio;
    /// - con una llamada o musica en marcha, su seccion;
    /// - la ultima en la que estuvo el panel;
    /// - y solo si aun no hubo ninguna, la del aviso visible (agente, correo, reunion).
    static func hoverTab(dragging: Bool, resume: Tab?, live: Tab?, last: Tab?, notice: Tab?) -> Tab? {
        if dragging { return .shelf }
        return resume ?? live ?? last ?? notice
    }

    /// Posición de la bandeja y el historial al reabrir el panel. Capturas
    /// siempre vuelve a la primera y no guarda una posición aquí.
    @ObservationIgnored var scrollMemory: [Tab: AnyHashable] = [:]

    /// Cada incremento pide seleccionar todo (⌘A) o copiar lo seleccionado (⌘C) en
    /// la seccion abierta; lo atienden la bandeja, el historial y las capturas.
    private(set) var selectAllRequest = 0
    private(set) var copyRequest = 0

    /// ⌘A y ⌘C del panel: solo en las secciones con tarjetas.
    func shortcut(_ shortcut: NotchPanel.Shortcut) -> Bool {
        guard isOpen, [.shelf, .clipboard, .screenshots].contains(tab) else { return false }
        switch shortcut {
        case .selectAll: selectAllRequest += 1
        case .copy: copyRequest += 1
        }
        return true
    }

    /// ⌘clic: marca o desmarca una.
    func toggleSelection(_ id: UUID) {
        if selection.remove(id) == nil { selection.insert(id) }
        selectionAnchor = id
    }

    /// ⇧clic: el rango desde la ultima marcada, en el orden en que se ven (`order`).
    func extendSelection(to id: UUID, in order: [UUID]) {
        selection = RangeSelection.extend(selection, anchor: selectionAnchor, to: id, in: order)
        selectionAnchor = id
    }

    /// Escape: primero quita la seleccion (en capturas, la de las capturas); sin
    /// nada seleccionado, cierra el panel.
    func escape(screenshots: ScreenshotLibrary) {
        if tab == .screenshots, !screenshots.selection.isEmpty {
            withAnimation(AppMotion.snappy) { screenshots.clearSelection() }
        } else if !selection.isEmpty {
            withAnimation(AppMotion.snappy) { selection = [] }
        } else {
            close()
        }
    }

    func beginDragOut() {
        isDraggingOut = true
        resumeTab = tab
        onDragOutStarted?()
    }

    func dropTargetChanged(_ targeted: Bool) {
        if targeted, !isDraggingOut {
            open(reason: isOpen ? openReason : .drag, tab: .shelf)
        }
        onDropTargetChanged?(targeted)
    }
}
