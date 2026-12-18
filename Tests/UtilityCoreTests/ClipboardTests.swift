import AppKit
import Testing
@testable import UtilityCore

@MainActor
@Test func richTextRoundTrip() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ClipboardTools(board: board)
    let rich = NSPasteboardItem()
    rich.setString("Hello", forType: .string)
    let html = Data("<b>Hello</b>".utf8)
    rich.setData(html, forType: .html)
    try #require(board.writeObjects([rich]))
    try #require(clipboard.stagePlainText())
    #expect(board.string(forType: .string) == "Hello")
    #expect(board.data(forType: .html) == nil)
    clipboard.restore()
    #expect(board.data(forType: .html) == html)
    try #require(clipboard.stagePlainText())
    board.clearContents()
    board.setString("Newer", forType: .string)
    clipboard.restore()
    #expect(board.string(forType: .string) == "Newer")
}

@MainActor
@Test func clipboardLinkSafety() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ClipboardTools(board: board)
    let original = "https://example.org/?key=5&utm_source=abc"
    board.setString(original, forType: .string)
    clipboard.watchLinks(true)
    defer { clipboard.watchLinks(false) }
    clipboard.checkLink()
    #expect(board.string(forType: .string) == original)
    board.clearContents()
    board.setString(original, forType: .string)
    clipboard.checkLink()
    #expect(board.string(forType: .string) == "https://example.org/?key=5")
    for type: NSPasteboard.PasteboardType in [.html, .fileURL, .init("org.nspasteboard.ConcealedType")] {
        let item = NSPasteboardItem()
        item.setString(original, forType: .string)
        item.setString("sample", forType: type)
        board.clearContents()
        try #require(board.writeObjects([item]))
        clipboard.checkLink()
        #expect(board.string(forType: .string) == original)
        if type != .html { #expect(!clipboard.stagePlainText()) }
    }
}
