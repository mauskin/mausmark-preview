import AppKit

enum MarkdownInputError: LocalizedError {
    case tooLarge, invalidUTF8, parse
    var errorDescription: String? {
        switch self {
        case .tooLarge: return "The file exceeds the parser's 2 GiB input limit."
        case .invalidUTF8: return "The file is not valid UTF-8."
        case .parse: return "The Markdown document could not be parsed."
        }
    }
}

enum MarkdownInput {
    static let openingBytes = 4 * 1024
    // The full parse reconciles open blocks and forward references later.
    static func renderOpening(_ data: Data, token: Cancellation) throws -> NSAttributedString? {
        var end = min(openingBytes, data.count)
        while end > 0 && end < data.count && data[end] & 0xc0 == 0x80 { end -= 1 }
        if let newline = data[..<end].lastIndex(of: 10), newline >= end / 2 {
            end = newline + 1
            if let blank = data[..<end].range(of: Data([10, 10]), options: .backwards),
               blank.upperBound >= end / 2 { end = blank.upperBound }
        }
        guard let doc = try parse(Data(data.prefix(end))) else { return nil }
        let output = try MarkdownRenderer(doc, cancellation: token).render()
        return output.length > 0 && !doc.failed ? output : nil
    }
    // mm_parse's input bound; there is no preview-specific size limit.
    static let limit = Int(Int32.max) - 64
    static func parse(_ data: Data) throws -> MarkdownDocument? {
        guard data.count <= limit else { throw MarkdownInputError.tooLarge }
        let bytes = data.starts(with: [0xef, 0xbb, 0xbf]) ? data.dropFirst(3) : data[...]
        guard String(data: bytes, encoding: .utf8) != nil else { throw MarkdownInputError.invalidUTF8 }
        if bytes.isEmpty { return nil }
        guard let doc = MarkdownDocument(data: Data(bytes)) else { throw MarkdownInputError.parse }
        return doc
    }
}

final class MarkdownDocument {
    let handle: OpaquePointer
    private var allocationFailed = false
    var failed: Bool { allocationFailed || mb_failed(handle) != 0 }
    init?(data: Data) {
        guard let value = data.withUnsafeBytes({ mb_create($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }) else { return nil }
        handle = value
    }
    deinit { mb_destroy(handle) }
    func type(_ i: Int) -> Int { Int(mb_type(handle, i)) }
    func level(_ i: Int) -> Int { Int(mb_level(handle, i)) }
    func flags(_ i: Int) -> Int { Int(mb_flags(handle, i)) }
    func end(_ i: Int) -> Int { mb_end(handle, i) }
    func content(_ i: Int) -> Int { mb_content(handle, i) }
    func text(_ i: Int, join: Bool = false, decode: Bool = false) -> String {
        guard let p = mb_text(handle, i, join ? 1 : 0, decode ? 1 : 0) else { allocationFailed = true; return "" }
        defer { mb_free(p) }
        return String(cString: p)
    }
    func textRun(_ i: Int, end: Int, join: Bool, decode: Bool, lines: Int32) -> (String, Int) {
        var next = i + 1
        guard let p = mb_text_run(handle, i, end, join ? 1 : 0, decode ? 1 : 0, lines, &next) else { allocationFailed = true; return ("", next) }
        defer { mb_free(p) }
        return (String(cString: p), next)
    }
    func destination(_ i: Int) -> String? {
        guard let p = mb_destination(handle, i) else { return nil }
        defer { mb_free(p) }
        return String(cString: p)
    }
    func title(_ i: Int) -> String? {
        guard let p = mb_title(handle, i) else { return nil }
        defer { mb_free(p) }
        return String(cString: p)
    }
}

// TextKit 2 does not lay out NSTextTable, so a table is one tab-aligned
// paragraph per row, each cell led by a tab. Column widths are known only at
// the end, when the tab stops are set on every row.
private final class TabTable {
    private let result: NSMutableAttributedString
    private var aligns: [Int: NSTextAlignment] = [:], widths: [Int: CGFloat] = [:]
    private var rows: [NSRange] = [], header = -1
    private var rowStart = 0, cellStart = 0
    private(set) var column = 0, inRow = false, inCell = false
    init(_ result: NSMutableAttributedString) { self.result = result }
    func beginRow() {
        if inRow { return }
        rowStart = result.length; column = 0; inRow = true
    }
    func beginCell(_ a: [NSAttributedString.Key: Any], header isHeader: Bool, align: (Int) -> NSTextAlignment?) {
        beginRow(); endCell()
        result.append(NSAttributedString(string: "\t", attributes: a))
        cellStart = result.length; inCell = true
        if aligns[column] == nil { aligns[column] = align(column) }
        if isHeader { header = rows.count }
    }
    func endCell() {
        guard inCell else { return }
        let width = result.attributedSubstring(from: NSRange(location: cellStart, length: result.length - cellStart)).size().width
        widths[column] = max(widths[column] ?? 0, ceil(width))
        column += 1; inCell = false
    }
    func endRow(_ a: [NSAttributedString.Key: Any]) {
        guard inRow else { return }
        endCell()
        result.append(NSAttributedString(string: "\n", attributes: a))
        rows.append(NSRange(location: rowStart, length: result.length - rowStart)); inRow = false
    }
    func finish(indent: CGFloat) {
        let start = indent + 8, gap: CGFloat = 20
        var tabs: [NSTextTab] = [], x = start
        for c in 0..<((widths.keys.max() ?? -1) + 1) {
            let w = widths[c] ?? 0
            switch aligns[c] ?? .left {
            case .right: tabs.append(NSTextTab(textAlignment: .right, location: x + w))
            case .center: tabs.append(NSTextTab(textAlignment: .center, location: x + w / 2))
            default: tabs.append(NSTextTab(textAlignment: .left, location: x))
            }
            x += w + gap
        }
        func style(_ spacing: CGFloat) -> NSMutableParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.tabStops = tabs; p.headIndent = start; p.lineSpacing = 3; p.paragraphSpacing = spacing
            return p
        }
        for (i, r) in rows.enumerated() { result.addAttribute(.paragraphStyle, value: style(i == rows.count - 1 ? 10 : 2), range: r) }
        guard header >= 0, header < rows.count - 1 else { return }
        let font = NSFont.systemFont(ofSize: 15)
        let dash = NSAttributedString(string: "─", attributes: [.font: font]).size().width
        let line = String(repeating: "─", count: max(1, Int(((x - gap - start) / dash).rounded(.up))))
        let p = style(2); p.firstLineHeadIndent = start
        result.insert(NSAttributedString(string: line + "\n", attributes: [.font: font, .foregroundColor: NSColor.separatorColor, .paragraphStyle: p]),
                      at: NSMaxRange(rows[header]))
    }
}

final class Cancellation {
    private let lock = NSLock()
    private var cancelled = false
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func check() throws { if isCancelled { throw CancellationError() } }
}

final class MarkdownRenderer {
    static let batchLength = 1 << 20 // UTF-16 units
    private typealias Attrs = [NSAttributedString.Key: Any]
    private let doc: MarkdownDocument
    private var result = NSMutableAttributedString(string: "")
    private let body = NSFont.systemFont(ofSize: 15)
    private lazy var prose = attrs(font: body, spacing: 10)
    private struct TraitKey: Hashable { let font: NSFont; let trait: UInt32 }
    private var traitFonts: [TraitKey: NSFont] = [:]

    private let cancellation: Cancellation?
    private(set) var visited = 0
    private var stopped = false

    init(_ doc: MarkdownDocument, cancellation: Cancellation? = nil) { self.doc = doc; self.cancellation = cancellation }
    // Conversion took most of the render time on emphasis-heavy documents. Rendering
    // runs off the main thread, so fonts come from descriptors, not NSFontManager.
    private func withTrait(_ font: NSFont, _ trait: NSFontDescriptor.SymbolicTraits) -> NSFont {
        let key = TraitKey(font: font, trait: trait.rawValue)
        if let cached = traitFonts[key] { return cached }
        let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait))
        let converted = NSFont(descriptor: descriptor, size: font.pointSize) ?? font
        traitFonts[key] = converted
        return converted
    }
    func render(onBatch: ((NSAttributedString) -> Void)? = nil) throws -> NSAttributedString {
        try cancellation?.check()
        let complete = onBatch == nil ? nil : NSMutableAttributedString(string: "")
        var threshold = 32 * 1024
        func flush() {
            guard let complete, let onBatch, result.length > 0 else { return }
            let batch = result
            result = NSMutableAttributedString(string: "")
            complete.append(batch)
            onBatch(batch)
        }
        blocks(0, indent: 0, quote: false, tight: false) {
            if onBatch != nil && self.result.length >= threshold {
                flush()
                // Supply scroll headroom early, then amortize TextKit storage edits.
                threshold = min(threshold * 2, Self.batchLength)
            }
        }
        if stopped { throw CancellationError() }
        flush()
        return complete ?? result
    }
    private func link(_ destination: String, _ a: inout Attrs) {
        guard let url = URL(string: destination), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else { return }
        a[.link] = url; a[.foregroundColor] = NSColor.linkColor; a[.underlineStyle] = NSUnderlineStyle.single.rawValue
    }
    private func children(_ i: Int, from: Int? = nil, _ visit: (Int) -> Void) {
        var n = from ?? i + 1
        while n < doc.end(i) && !stopped {
            visit(n)
            let next = doc.end(n); if next <= n { break }; n = next
            // A superseded preview stops here instead of rendering to the end.
            visited += 1
            if visited & 255 == 0, cancellation?.isCancelled == true { stopped = true }
        }
    }
    private func attrs(font: NSFont, color: NSColor = .labelColor, indent: CGFloat = 0, spacing: CGFloat = 8) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.headIndent = indent; p.firstLineHeadIndent = indent
        p.paragraphSpacing = spacing; p.lineSpacing = 3
        return [.font: font, .foregroundColor: color, .paragraphStyle: p]
    }
    private func append(_ s: String, _ a: [NSAttributedString.Key: Any]) { result.append(NSAttributedString(string: s, attributes: a)) }
    private func blocks(_ i: Int, indent: CGFloat, quote: Bool, tight: Bool, afterBlock: () -> Void = {}) {
        children(i) { n in
            defer { afterBlock() }
            let kind = doc.type(n)
            let color: NSColor = quote ? .secondaryLabelColor : .labelColor
            switch kind {
            case MB_PARAGRAPH, MB_HEADING:
                let size: CGFloat = kind == MB_HEADING ? [28, 24, 21, 19, 17, 15][max(0, min(5, doc.level(n) - 1))] : 15
                let font = kind == MB_HEADING ? NSFont.boldSystemFont(ofSize: size) : body
                var a = kind == MB_PARAGRAPH && !quote && !tight && indent == 0 ? prose : attrs(font: font, color: color, indent: indent, spacing: tight ? 2 : 10)
                if kind == MB_HEADING {
                    let paragraph = (a[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                    paragraph.paragraphSpacingBefore = 16
                    a[.paragraphStyle] = paragraph
                }
                let first = n + 1, end = doc.end(n)
                if first < end && doc.type(first) == MB_TEXT && doc.level(first) == MB_JOIN_NONE {
                    let (value, next) = doc.textRun(first, end: end, join: true, decode: true, lines: Int32(MB_LINES_SOFT))
                    if next == end { append(value + "\n", a); return }
                    append(value, a); inlines(n, a, from: next)
                } else { inlines(n, a) }
                append("\n", a)
            case MB_BLOCKQUOTE: blocks(n, indent: indent + 22, quote: true, tight: tight)
            case MB_LIST:
                var number = Int(doc.text(n)) ?? 1
                let ordered = doc.flags(n) & MB_LIST_ORDERED != 0
                let loose = doc.flags(n) & MB_LIST_LOOSE != 0
                children(n) { item in
                    var a = attrs(font: body, color: color, indent: indent, spacing: loose ? 8 : 2)
                    let paragraph = (a[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                    paragraph.firstLineHeadIndent = indent
                    paragraph.headIndent = indent + 24
                    paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent + 24)]
                    a[.paragraphStyle] = paragraph
                    append(ordered ? "\(number).\t" : "•\t", a)
                    number += 1
                    blocks(item, indent: indent + 24, quote: quote, tight: !loose)
                }
            case MB_CODE_BLOCK, MB_HTML_BLOCK, MB_CUSTOM:
                var a = attrs(font: .monospacedSystemFont(ofSize: 13, weight: .regular), color: color, indent: indent + 10, spacing: 10)
                a[.backgroundColor] = NSColor.controlBackgroundColor
                let paragraph = (a[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                paragraph.lineBreakMode = .byCharWrapping
                a[.paragraphStyle] = paragraph
                if doc.end(n) > n + 1 { inlines(n, a, literal: true, from: kind == MB_CODE_BLOCK ? doc.content(n) : nil) }
                else { append(doc.text(n), a) }
                append("\n", a)
            case MB_THEMATIC_BREAK: append("────────────────────\n", attrs(font: body, color: .separatorColor, indent: indent, spacing: 10))
            case MB_REF_DEFS, MB_REF_DEF: break
            case MB_TABLE: table(n, indent: indent, color: color)
            default: blocks(n, indent: indent, quote: quote, tight: tight)
            }
        }
    }
    // The first row is the header and fixes the columns and their alignment;
    // other rows may have fewer cells (padded) or more (dropped, as in GFM).
    private func table(_ n: Int, indent: CGFloat, color: NSColor) {
        let table = TabTable(result)
        var aligns: [NSTextAlignment] = []
        var header = true
        children(n) { r in
            var sources: [Int] = []
            children(r) { sources.append($0) }
            if header {
                aligns = sources.map {
                    switch doc.level($0) {
                    case MB_ALIGN_CENTER: return .center
                    case MB_ALIGN_RIGHT: return .right
                    default: return .left
                    }
                }
            }
            let a = attrs(font: header ? .boldSystemFont(ofSize: 15) : body, color: color, spacing: 0)
            table.beginRow()
            for column in 0..<aligns.count {
                table.beginCell(a, header: header) { aligns[$0] }
                if column < sources.count { inlines(sources[column], a) }
            }
            table.endRow(a)
            header = false
        }
        table.finish(indent: indent)
    }
    private func inlines(_ i: Int, _ a: [NSAttributedString.Key: Any], literal: Bool = false, from: Int? = nil) {
        var afterHardBreak = false
        var skipUntil = 0
        func trimTrailingWhitespace() {
            while result.length > 0 {
                let c = (result.string as NSString).character(at: result.length - 1)
                if c != 32 && c != 9 { break }
                result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1))
            }
        }
        children(i, from: from) { n in
            if n < skipUntil { return }
            switch doc.type(n) {
            case MB_TEXT, MB_LITERAL_TEXT:
                if !literal && doc.level(n) == MB_JOIN_NL && !afterHardBreak { trimTrailingWhitespace() }
                var (value, next) = doc.textRun(n, end: doc.end(i), join: !afterHardBreak, decode: !literal && doc.type(n) == MB_TEXT,
                                                   lines: Int32(literal ? MB_LINES_LITERAL : MB_LINES_SOFT))
                if !literal && !afterHardBreak && doc.level(n) == MB_JOIN_NL && value.hasPrefix("\n") {
                    value.replaceSubrange(value.startIndex...value.startIndex, with: " ")
                }
                skipUntil = next
                append(value, a)
                afterHardBreak = false
            case MB_EMPH, MB_STRONG:
                var b = a
                let font = (a[.font] as? NSFont) ?? body
                b[.font] = withTrait(font, doc.type(n) == MB_EMPH ? .italic : .bold)
                inlines(n, b, literal: literal)
            case MB_CODE_SPAN:
                var b = a; b[.font] = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular); b[.backgroundColor] = NSColor.controlBackgroundColor
                inlines(n, b, literal: true)
            case MB_LINK:
                var b = a
                if let title = doc.title(n) { b[.toolTip] = title }
                if let destination = doc.destination(n) { link(destination, &b) }
                inlines(n, b, from: doc.content(n))
            case MB_IMAGE:
                append("[Image: ", a); inlines(n, a, from: doc.content(n)); append("]", a)
            case MB_HTML_INLINE:
                // Continuation lines of a multiline tag flow like soft breaks.
                var b = a; b[.font] = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
                append((doc.level(n) == MB_JOIN_NONE ? "" : " ") + doc.text(n), b)
            case MB_HARD_BREAK: trimTrailingWhitespace(); append("\n", a); afterHardBreak = true
            case MB_URL, MB_TITLE, MB_LABEL: break
            default: inlines(n, a, literal: literal)
            }
        }
    }
}
