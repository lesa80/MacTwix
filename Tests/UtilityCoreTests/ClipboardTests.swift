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

@MainActor
@Test func layoutUsesReadableSelectionWithoutCopy() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ClipboardTools(board: board)
    let rich = NSPasteboardItem()
    rich.setString("original", forType: .string)
    rich.setString("<b>original</b>", forType: .html)
    try #require(board.writeObjects([rich]))
    let staged = await clipboard.stageCorrection(selection: "Ghbdtn!", requestCopy: {
        Issue.record("Copy is unnecessary when a selection is readable")
        return false
    }, stillFocused: { true })
    try #require(staged)
    #expect(board.string(forType: .string) == "Привет!")
    clipboard.restore()
    #expect(board.string(forType: .html) == "<b>original</b>")
    #expect(board.string(forType: .string) == "original")
}

@MainActor
@Test func layoutCopiesOnceThenRestores() async throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ClipboardTools(board: board)
    board.setString("original", forType: .string)
    let staged = await clipboard.stageCorrection(selection: nil, requestCopy: {
        Task { @MainActor in
            board.clearContents()
            board.setString("Руддщ", forType: .string)
        }
        return true
    }, stillFocused: { true })
    try #require(staged)
    #expect(board.string(forType: .string) == "Hello")
    board.clearContents()
    board.setString("newer", forType: .string)
    clipboard.restore()
    #expect(board.string(forType: .string) == "newer")
}

@MainActor
@Test func layoutRefusesStaleClipboard() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ClipboardTools(board: board)
    board.setString("stale", forType: .string)
    let staged = await clipboard.stageCorrection(selection: nil, requestCopy: { true }, stillFocused: { true })
    #expect(!staged)
    #expect(board.string(forType: .string) == "stale")
}

@MainActor
@Test func layoutAbortsOnFocusChange() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = ClipboardTools(board: board)
    board.setString("original", forType: .string)
    var focused = true
    let staged = await clipboard.stageCorrection(selection: nil, requestCopy: {
        board.clearContents()
        board.setString("Ghbdtn", forType: .string)
        focused = false
        return true
    }, stillFocused: { focused })
    #expect(!staged)
    #expect(board.string(forType: .string) == "original")
}

@MainActor
@Test func layoutWorksWithEmptyClipboard() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    let clipboard = ClipboardTools(board: board)
    let staged = await clipboard.stageCorrection(selection: "Ghbdtn", requestCopy: { false }, stillFocused: { true })
    #expect(staged)
    clipboard.restore()
    #expect(board.string(forType: .string) == nil)
}
