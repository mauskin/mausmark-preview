import XCTest
import AppKit

final class MarkdownTests: XCTestCase {
    private func render(_ source: String) -> NSAttributedString {
        try! MarkdownRenderer(MarkdownDocument(data: Data(source.utf8))!).render()
    }
    func testNestedEmphasisAndLiteralCode() {
        let output = render("**strong *nested*** and &amp; `&amp;`\n")
        XCTAssertTrue(output.string.contains("strong nested and & &amp;"))
        let range = (output.string as NSString).range(of: "nested")
        let font = output.attribute(.font, at: range.location, effectiveRange: nil) as! NSFont
        let traits = NSFontManager.shared.traits(of: font)
        XCTAssertTrue(traits.contains(.boldFontMask))
        XCTAssertTrue(traits.contains(.italicFontMask))
    }
    func testOrderedListAndNestedItems() {
        let output = render("3. first\n   - nested\n4. second\n")
        XCTAssertTrue(output.string.contains("3.\tfirst"))
        XCTAssertTrue(output.string.contains("•\tnested"))
        XCTAssertTrue(output.string.contains("4.\tsecond"))
    }
    func testUnicodeReferencesFirstDefinitionWins() {
        let output = render("[link][STRASSE]\n\n[Straße]: https://first.example\n[STRASSE]: https://second.example\n")
        let range = (output.string as NSString).range(of: "link")
        XCTAssertEqual((output.attribute(.link, at: range.location, effectiveRange: nil) as? URL)?.absoluteString, "https://first.example")
    }
    func testInlineLinkTitleAndNestedFormatting() {
        let output = render("[normal **bold**](https://example.com \"A &amp; B \\\"quoted\\\"\") [plain](https://plain.example) [empty](https://empty.example \"\")\n")
        let text = output.string as NSString
        for label in ["normal", "bold"] {
            let index = text.range(of: label).location
            XCTAssertEqual(output.attribute(.toolTip, at: index, effectiveRange: nil) as? String, "A & B \"quoted\"")
            XCTAssertEqual((output.attribute(.link, at: index, effectiveRange: nil) as? URL)?.absoluteString, "https://example.com")
        }
        let bold = text.range(of: "bold").location
        let font = output.attribute(.font, at: bold, effectiveRange: nil) as! NSFont
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
        XCTAssertNil(output.attribute(.toolTip, at: text.range(of: "plain").location, effectiveRange: nil))
        XCTAssertEqual(output.attribute(.toolTip, at: text.range(of: "empty").location, effectiveRange: nil) as? String, "")
    }
    func testReferenceLinkTitleUsesFirstUnicodeDefinition() {
        let output = render("[link][STRASSE] [none][other]\n\n[Straße]: https://first.example \"First &#38; \\*title\\*\"\n[STRASSE]: https://second.example \"Wrong\"\n[other]: https://other.example\n")
        let text = output.string as NSString
        let index = text.range(of: "link").location
        XCTAssertEqual(output.attribute(.toolTip, at: index, effectiveRange: nil) as? String, "First & *title*")
        XCTAssertEqual((output.attribute(.link, at: index, effectiveRange: nil) as? URL)?.absoluteString, "https://first.example")
        XCTAssertNil(output.attribute(.toolTip, at: text.range(of: "none").location, effectiveRange: nil))
    }
    func testLinkTitleEntityBeforeEscapeProcessing() {
        let output = render("[x](https://example.com \"&#92;&quot; &#38; \\&amp;\")\n")
        XCTAssertEqual(output.attribute(.toolTip, at: 0, effectiveRange: nil) as? String, "\" & &")
    }
    func testImageAndHTMLFallback() {
        let output = render("![alt](image.png) <span>literal</span>\n")
        XCTAssertTrue(output.string.contains("[Image: alt]"))
        XCTAssertTrue(output.string.contains("<span>literal</span>"))
    }
    func testEscapesEntitiesAndRawCodeBlock() {
        let output = render("\\*not emphasis\\* &#65; &copy;\n\n```\n&amp;\n```\n")
        XCTAssertTrue(output.string.contains("*not emphasis* A ©"))
        XCTAssertTrue(output.string.contains("&amp;"))
    }
    func testEntityAtLongTextChunkBoundary() {
        let output = render(String(repeating: "a", count: 65533) + "&amp; tail")
        XCTAssertTrue(output.string.hasSuffix("& tail\n"))
    }
    func testBreaksAndInactiveLinks() {
        let output = render("first  \nsecond\nthird [unsafe](file:///tmp/x)\n")
        XCTAssertTrue(output.string.contains("first\nsecond third unsafe"), output.string.debugDescription)
        let range = (output.string as NSString).range(of: "unsafe")
        XCTAssertNil(output.attribute(.link, at: range.location, effectiveRange: nil))
    }
    func testSoftBreaksFlowAcrossInlineFormatting() {
        XCTAssertEqual(render("ordinary\nwrapped prose\n").string, "ordinary wrapped prose\n")
        XCTAssertEqual(render("before *italic\ntext* after\n**bold**\nend\n").string, "before italic text after bold end\n")
        XCTAssertEqual(render("*italic*\n**bold**\n[link](https://example.com)\nend\n").string, "italic bold link end\n")
    }
    func testHardBreaksAndLiteralWhitespaceRemain() {
        XCTAssertEqual(render("one  \ntwo\\\nthree\nfour\n").string, "one\ntwo\nthree four\n")
        XCTAssertEqual(render("before  \n*italic*\nafter\n").string, "before\nitalic after\n")
        XCTAssertEqual(render("*before  \nafter*\nend\n").string, "before\nafter end\n")
        let output = render("`inline\ncode`\n\n```\nfirst\n  second\n```\n\n<div>\nraw\n</div>\n")
        XCTAssertTrue(output.string.contains("inline code"), output.string.debugDescription)
        XCTAssertTrue(output.string.contains("first\n  second\n"), output.string.debugDescription)
        XCTAssertTrue(output.string.contains("<div>\nraw\n</div>"), output.string.debugDescription)
    }
    func testTableColumnsAlignmentAndRaggedRows() {
        let output = render("| a | b |\n|:-|-:|\n| 1 | *2* |\n| 3 |\n| 4 | 5 | 6 |\n")
        let rows = output.string.components(separatedBy: "\n")
        XCTAssertEqual(rows[0], "\ta\tb")
        XCTAssertTrue(rows[1].allSatisfy { $0 == "─" }, rows[1])
        XCTAssertEqual(Array(rows[2...5]), ["\t1\t2", "\t3\t", "\t4\t5", ""])
        let style = output.attribute(.paragraphStyle, at: (output.string as NSString).range(of: "2").location, effectiveRange: nil) as! NSParagraphStyle
        XCTAssertEqual(style.tabStops.map(\.alignment), [.left, .right])
        XCTAssertLessThan(style.tabStops[0].location, style.tabStops[1].location)
    }
    func testPreviewStaysOnTextKit2() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        try Data("# t\n\n> quote\n\n| a | b |\n|---|---|\n| 1 | 2 |\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let controller = PreviewViewController(); _ = controller.view
        let ready = expectation(description: "ready")
        controller.preparePreviewOfFile(at: url) { _ in ready.fulfill() }
        wait(for: [ready], timeout: 5)
        let text = controller.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        XCTAssertTrue(text.string.contains("\t1\t2"))
        XCTAssertNotNil(text.textLayoutManager)
        controller.viewDidDisappear()
    }
    func testMultilineInlineHTML() {
        XCTAssertEqual(render("foo <a\nhref=\"x\">y</a>\n").string, "foo <a href=\"x\">y</a>\n")
    }
    func testProgressivePreviewResolvesReferencesAndPreservesSelection() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        let source = "# Book\n\n[link][end]\n\n" + String(repeating: "A paragraph 🐋.\n\n", count: 6000)
            + "[end]: https://example.com\n\nLast paragraph.\n"
        try Data(source.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let controller = PreviewViewController()
        let text = controller.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        let ready = expectation(description: "opening")
        controller.preparePreviewOfFile(at: url) { _ in
            XCTAssertTrue(text.string.hasPrefix("Book\n"))
            XCTAssertFalse(text.string.contains("Last paragraph."))
            text.setSelectedRange(NSRange(location: 0, length: 4))
            ready.fulfill()
        }
        wait(for: [ready], timeout: 5)
        let finished = expectation(for: NSPredicate { _, _ in text.string.hasSuffix("Last paragraph.\n") }, evaluatedWith: nil)
        wait(for: [finished], timeout: 5)
        XCTAssertTrue(text.textStorage!.isEqual(to: render(source)))
        XCTAssertEqual(text.selectedRange(), NSRange(location: 0, length: 4))
        controller.viewDidDisappear()
    }
    func testOpeningEndsInsideUTF8ScalarInLongParagraph() throws {
        let line = String(repeating: "a", count: MarkdownInput.openingBytes - 1)
        let bytes = Data((line + "🐋tail").utf8)
        XCTAssertEqual(try MarkdownInput.renderOpening(bytes, token: Cancellation())?.string, line + "\n")
    }
    func testLibraryMatchesHeaderABI() {
        XCTAssertEqual(Int(mb_abi_version()), MB_ABI_VERSION)
    }
    func testCancelledRenderStopsEarly() {
        let doc = MarkdownDocument(data: Data(String(repeating: "para *em*\n\n", count: 10000).utf8))!
        let token = Cancellation(); token.cancel()
        let renderer = MarkdownRenderer(doc, cancellation: token)
        XCTAssertThrowsError(try renderer.render()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertLessThanOrEqual(renderer.visited, 256)
    }
    func testLooseListHasMoreSpacing() {
        let tight = render("- first\n- second\n")
        let loose = render("- first\n\n- second\n")
        let t = tight.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle
        let l = loose.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as! NSParagraphStyle
        XCTAssertGreaterThan(l.paragraphSpacing, t.paragraphSpacing)
        XCTAssertGreaterThan(t.headIndent, t.firstLineHeadIndent)
    }
    func testRepeatedDocumentOwnership() {
        for _ in 0..<1000 { autoreleasepool { XCTAssertNotNil(MarkdownDocument(data: Data("# hello".utf8))) } }
        XCTAssertNotNil(MarkdownDocument(data: Data(repeating: 65, count: 6 * 1024 * 1024)))
        XCTAssertNil(mb_create(nil, 1))
    }
    func testInputValidation() throws {
        XCTAssertNil(try MarkdownInput.parse(Data()))
        XCTAssertNil(try MarkdownInput.parse(Data([0xef, 0xbb, 0xbf])))
        XCTAssertNotNil(try MarkdownInput.parse(Data([0xef, 0xbb, 0xbf, 0x61])))
        XCTAssertThrowsError(try MarkdownInput.parse(Data([0xff]))) { XCTAssertEqual($0 as? MarkdownInputError, .invalidUTF8) }
        XCTAssertThrowsError(try MarkdownInput.parse(Data(count: MarkdownInput.limit + 1))) { XCTAssertEqual($0 as? MarkdownInputError, .tooLarge) }
    }
    func testRapidRequestsKeepLatestResult() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("first.md"), second = dir.appendingPathComponent("second.md")
        try Data(repeating: 97, count: 1024 * 1024).write(to: first)
        try Data("latest".utf8).write(to: second)
        let controller = PreviewViewController()
        _ = controller.view
        let done = expectation(description: "both requests complete"); done.expectedFulfillmentCount = 2
        controller.preparePreviewOfFile(at: first) { _ in done.fulfill() }
        controller.preparePreviewOfFile(at: second) { _ in done.fulfill() }
        wait(for: [done], timeout: 10)
        let text = controller.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        XCTAssertTrue(text.string.contains("latest"))
    }
    func testLiveRefreshWriteReplacementAndCleanup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("live.md")
        try Data("initial content".utf8).write(to: url)
        let controller = PreviewViewController()
        _ = controller.view
        let ready = expectation(description: "initial preview")
        controller.preparePreviewOfFile(at: url) { _ in ready.fulfill() }
        wait(for: [ready], timeout: 5)
        let text = controller.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        text.setSelectedRange(NSRange(location: 2, length: 4))

        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: 0)
        try file.write(contentsOf: Data("updated content".utf8))
        try file.close()
        wait(for: [expectation(for: NSPredicate { _, _ in text.string.contains("updated content") }, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(text.selectedRange(), NSRange(location: 2, length: 4))

        try Data("atomic replacement".utf8).write(to: url, options: .atomic)
        wait(for: [expectation(for: NSPredicate { _, _ in text.string.contains("atomic replacement") }, evaluatedWith: nil)], timeout: 5)
        try FileManager.default.removeItem(at: url)
        let missing = expectation(description: "missing file retains previous content")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { missing.fulfill() }
        wait(for: [missing], timeout: 2)
        XCTAssertTrue(text.string.contains("atomic replacement"))
        let recreated = expectation(description: "recreate file")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            try? Data("recreated content".utf8).write(to: url)
            recreated.fulfill()
        }
        wait(for: [recreated], timeout: 2)
        wait(for: [expectation(for: NSPredicate { _, _ in text.string.contains("recreated content") }, evaluatedWith: nil)], timeout: 5)
        controller.viewDidDisappear()
        try Data("after close".utf8).write(to: url, options: .atomic)
        let pause = expectation(description: "watch stopped")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { pause.fulfill() }
        wait(for: [pause], timeout: 3)
        XCTAssertTrue(text.string.contains("recreated content"))
    }
    func testLiveRefreshDebouncesBurstAndSwitchesFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("first.md"), second = dir.appendingPathComponent("second.md")
        try Data("initial".utf8).write(to: first)
        try Data("second file".utf8).write(to: second)
        let controller = PreviewViewController(); _ = controller.view
        let ready = expectation(description: "ready")
        var completions = 0
        controller.preparePreviewOfFile(at: first) { _ in completions += 1; ready.fulfill() }
        wait(for: [ready], timeout: 5)
        let text = controller.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        var edits = 0
        let observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: text.textStorage, queue: .main) { _ in edits += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        for i in 0..<5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(i * 25)) {
                try? Data("burst \(i)".utf8).write(to: first)
            }
        }
        wait(for: [expectation(for: NSPredicate { _, _ in text.string.contains("burst 4") }, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(edits, 1)
        XCTAssertEqual(completions, 1)
        try Data("stale pending refresh".utf8).write(to: first)
        let eventDelay = expectation(description: "allow event before switching")
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) { eventDelay.fulfill() }
        wait(for: [eventDelay], timeout: 2)
        let switched = expectation(description: "switched")
        controller.preparePreviewOfFile(at: second) { _ in switched.fulfill() }
        wait(for: [switched], timeout: 5)
        try Data("obsolete".utf8).write(to: first, options: .atomic)
        let pause = expectation(description: "old watcher stopped")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { pause.fulfill() }
        wait(for: [pause], timeout: 3)
        XCTAssertTrue(text.string.contains("second file"))
        XCTAssertEqual(completions, 1)
        controller.viewDidDisappear()
    }
    func testAttributeChangeDoesNotReload() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        try Data("preview".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let controller = PreviewViewController(); _ = controller.view
        let ready = expectation(description: "ready")
        controller.preparePreviewOfFile(at: url) { _ in ready.fulfill() }
        wait(for: [ready], timeout: 5)
        let text = controller.view.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        var edits = 0
        let observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: text.textStorage, queue: .main) { _ in edits += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        // Finder sets this attribute whenever Quick Look opens a file.
        var date = [UInt8](repeating: 1, count: 16)
        XCTAssertEqual(setxattr(url.path, "com.apple.lastuseddate#PS", &date, date.count, 0, 0), 0)
        let pause = expectation(description: "no reload")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { pause.fulfill() }
        wait(for: [pause], timeout: 2)
        XCTAssertEqual(edits, 0)
        controller.viewDidDisappear()
    }
    func testWatcherDoesNotRetainController() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        try Data("preview".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        final class WeakBox { weak var value: PreviewViewController? }
        let box = WeakBox()
        autoreleasepool {
            let controller = PreviewViewController()
            box.value = controller
            _ = controller.view
            let ready = expectation(description: "preview ready")
            controller.preparePreviewOfFile(at: url) { _ in ready.fulfill() }
            wait(for: [ready], timeout: 5)
            controller.viewDidDisappear()
        }
        let pause = expectation(description: "release callbacks")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { pause.fulfill() }
        wait(for: [pause], timeout: 2)
        XCTAssertNil(box.value)
    }
}
