import AppKit
import SwiftData
import XCTest
@testable import Nook

@MainActor
final class ItemStoreTests: XCTestCase {
    private var container: ModelContainer!
    private var directory: URL!
    private var store: ItemStore!

    override func setUp() async throws {
        container = try ModelContainer(
            for: NotchItem.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = ItemStore(context: container.mainContext, itemsDirectory: directory)
        store.historyLimit = { 3 }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func items(_ origin: ItemOrigin) throws -> [NotchItem] {
        let raw = origin.rawValue
        return try container.mainContext.fetch(FetchDescriptor<NotchItem>(
            predicate: #Predicate { $0.originRaw == raw },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        ))
    }

    func testCopyingSameTextTwiceMovesItToTopWithoutDuplicating() throws {
        store.captureText("uno")
        store.captureText("dos")
        store.captureText("uno")
        let history = try items(.clipboard)
        XCTAssertEqual(history.map(\.text), ["uno", "dos"])
    }

    /// Varios textos seleccionados: un solo texto, uno por linea, en su orden.
    func testCopyingSeveralTextsJoinsThemByLine() throws {
        store.addShelfText("uno")
        store.addShelfText("dos")
        let selected = try items(.shelf).reversed().map { $0 }
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("NookTest-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        store.copyItems(selected, pasteboard: pasteboard)
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
        XCTAssertEqual(pasteboard.string(forType: .string), "uno\ndos")
    }

    /// Archivos y texto mezclados: un elemento del portapapeles por cada uno, como
    /// las capturas seleccionadas.
    func testCopyingFilesAndTextCopiesEveryItem() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["a.pdf", "b.pdf"] { try Data("x".utf8).write(to: directory.appendingPathComponent(name)) }
        store.addShelfFile(StagedFile(id: UUID(), name: "a.pdf", relativePath: "a.pdf"))
        store.addShelfFile(StagedFile(id: UUID(), name: "b.pdf", relativePath: "b.pdf"))
        store.addShelfText("nota")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("NookTest-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        store.copyItems(try items(.shelf), pasteboard: pasteboard)
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 3)
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(Set(urls?.map(\.lastPathComponent) ?? []), ["a.pdf", "b.pdf"])
        XCTAssertEqual(pasteboard.pasteboardItems?.compactMap { $0.string(forType: .string) }, ["nota"])
    }

    /// Borrar varios seleccionados: se van ellos y sus archivos; el resto se queda.
    func testDeletingSeveralRemovesThemAndTheirFiles() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ids = (0..<3).map { _ in UUID() }
        for id in ids {
            let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: folder.appendingPathComponent("f.txt"))
            store.addShelfFile(StagedFile(id: id, name: "f.txt", relativePath: "\(id.uuidString)/f.txt"))
        }
        let shelf = try items(.shelf)
        store.delete(shelf.filter { $0.id != ids[1] })
        XCTAssertEqual(try items(.shelf).map(\.id), [ids[1]])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent(ids[0].uuidString).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent(ids[1].uuidString).path))
    }

    func testBlankTextIsIgnored() throws {
        store.captureText("   \n")
        XCTAssertTrue(try items(.clipboard).isEmpty)
    }

    func testHistoryIsTrimmedButPinnedItemsSurvive() throws {
        store.captureText("fijado")
        try items(.clipboard).first.map(store.togglePin)
        for text in ["a", "b", "c", "d"] { store.captureText(text) }

        let history = try items(.clipboard)
        XCTAssertEqual(history.filter { !$0.isPinned }.map(\.text), ["d", "c", "b"])
        XCTAssertEqual(history.filter(\.isPinned).map(\.text), ["fijado"])
    }

    func testClearHistoryKeepsPinned() throws {
        store.captureText("a")
        store.captureText("b")
        try items(.clipboard).first.map(store.togglePin)
        store.clearHistory()
        XCTAssertEqual(try items(.clipboard).map(\.text), ["b"])
    }

    func testShelfFileIsCopiedAndRemovedWithItsFolder() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("nota-\(UUID().uuidString).txt")
        try Data("hola".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let staged = try ItemStore.stageFile(source, in: directory)
        store.addShelfFile(staged)

        let item = try XCTUnwrap(try items(.shelf).first)
        let copy = try XCTUnwrap(store.fileURL(for: item))
        XCTAssertNotEqual(copy, source)
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "hola")

        store.delete(item)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "El original no se toca")
    }

    func testImageIsStoredAsPNG() async throws {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        await store.captureImage(try XCTUnwrap(image.tiffRepresentation))

        let item = try XCTUnwrap(try items(.clipboard).first)
        XCTAssertEqual(item.kind, .image)
        XCTAssertEqual(store.fileURL(for: item)?.pathExtension, "png")
    }

    /// La misma imagen copiada dos veces sube la existente, no se duplica.
    func testSameImageTwiceIsNotDuplicated() async throws {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        let data = try XCTUnwrap(image.tiffRepresentation)
        await store.captureImage(data)
        await store.captureImage(data)
        XCTAssertEqual(try items(.clipboard).count, 1)
    }

    func testOwnPasteboardWriteIsRemembered() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        store.captureText("hola")
        let item = try XCTUnwrap(try items(.clipboard).first)

        store.copyToPasteboard(item, pasteboard: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "hola")
        XCTAssertEqual(store.ownChangeCount, pasteboard.changeCount)
    }

    func testPasswordManagerContentIsIgnored() {
        XCTAssertTrue(ClipboardFilter.shouldIgnore(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertFalse(ClipboardFilter.shouldIgnore(types: ["public.utf8-plain-text"]))
    }

    func testSearchMatchesTextAndFileNames() {
        let text = NotchItem(kind: .text, origin: .clipboard, text: "Factura Marzo", contentHash: "1")
        let file = NotchItem(kind: .file, origin: .clipboard, fileName: "informe.pdf", contentHash: "2")
        XCTAssertTrue(text.matches("factura"))
        XCTAssertTrue(file.matches("INFORME"))
        XCTAssertFalse(file.matches("factura"))
    }
}
