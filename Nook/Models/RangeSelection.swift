/// ⇧clic en la bandeja, el historial o las capturas: elige de una vez todo lo que
/// va del ultimo elemento marcado al pulsado.
enum RangeSelection {
    /// Añade a `selection` lo que va de `anchor` a `target`, los dos incluidos, en el
    /// orden en que se ven. Sin ancla, o si ya no se ve (filtro, busqueda), solo `target`.
    static func extend<ID: Hashable>(_ selection: Set<ID>, anchor: ID?, to target: ID, in order: [ID]) -> Set<ID> {
        guard let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: target) else {
            return selection.union([target])
        }
        return selection.union(order[min(from, to)...max(from, to)])
    }
}
