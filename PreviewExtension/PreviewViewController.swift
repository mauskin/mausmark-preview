import AppKit
import QuickLookUI
import Darwin

private final class PreviewTextView: NSTextView {
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        textContainerInset = NSSize(width: max(32, (size.width - 760) / 2), height: 24)
    }
}

// A vnode source follows an inode, not a pathname. Polling only the pathname's
// identity lets us reattach after an atomic save without watching its directory.
private final class FileWatcher {
    private let url: URL
    private let changed: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var timer: DispatchSourceTimer?
    private var identity: (dev_t, ino_t)?

    init(url: URL, changed: @escaping () -> Void) {
        self.url = url; self.changed = changed
        reattach()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.checkIdentity() }
        self.timer = timer; timer.resume()
    }
    private func checkIdentity() {
        var info = stat()
        let exists = url.withUnsafeFileSystemRepresentation { path in path.map { stat($0, &info) == 0 } ?? false }
        if !exists {
            if identity != nil { detach(); changed() }
        } else if identity == nil || identity!.0 != info.st_dev || identity!.1 != info.st_ino {
            reattach()
            if identity != nil { changed() }
        }
    }
    private func detach() { source?.cancel(); source = nil; identity = nil }
    private func reattach() {
        detach()
        let fd = url.withUnsafeFileSystemRepresentation { path in path.map { open($0, O_EVTONLY) } ?? -1 }
        guard fd >= 0 else { return }
        var info = stat()
        guard fstat(fd, &info) == 0 else { close(fd); return }
        identity = (info.st_dev, info.st_ino)
        // No .attrib: Finder writes a last-used-date xattr whenever Quick Look opens the
        // file, which would re-render every preview right after it appears.
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete, .revoke], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let self = self, let source = source else { return }
            if !source.data.intersection([.rename, .delete, .revoke]).isEmpty { self.reattach() }
            self.changed()
        }
        source.setCancelHandler { close(fd) }
        self.source = source; source.resume()
    }
    func stop() { timer?.cancel(); timer = nil; detach() }
    deinit { stop() }
}

final class PreviewViewController: NSViewController, QLPreviewingController, NSTextViewDelegate {
    private var text = PreviewTextView(usingTextLayoutManager: true)
    private var generation = 0
    private var cancellation: Cancellation?
    private lazy var mode = NSSegmentedControl(labels: ["Document", "Plain Text"], trackingMode: .selectOne,
                                               target: self, action: #selector(changePreviewMode))
    private var rendered: NSAttributedString?
    private var source = ""
    private var watcher: FileWatcher?
    private var pendingRefresh: DispatchWorkItem?
    private var previewURL: URL?
    private var suspended = false
    private func configureTextView(in scroll: NSScrollView) {
        text.isEditable = false; text.isSelectable = true; text.delegate = self
        text.isAutomaticLinkDetectionEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isVerticallyResizable = true; text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 32, height: 24)
        // TextKit 2 lays out only what is visible. Reading text.layoutManager, or
        // NSTextTable/NSTextBlock in the content, would switch the view to TextKit 1.
        // Link colors come from the rendered string.
        text.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        scroll.documentView = text
    }
    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        configureTextView(in: scroll)
        let container = NSView()
        for child in [mode as NSView, scroll] {
            child.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(child)
        }
        NSLayoutConstraint.activate([
            mode.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            mode.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            scroll.topAnchor.constraint(equalTo: mode.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        view = container
    }
    @objc private func changePreviewMode() { display(preservePosition: false) }
    private func display(preservePosition: Bool) {
        guard let rendered else { return }
        let content = mode.selectedSegment == 1 ? NSAttributedString(string: source, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            .foregroundColor: NSColor.textColor
        ]) : rendered
        setContent(content, preservePosition: preservePosition)
    }
    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        stopWatching(); previewURL = url; suspended = false; rendered = nil; source = ""
        mode.selectedSegment = 0; mode.isEnabled = true; mode.setEnabled(false, forSegment: 1)
        // Clearing a laid-out book through text.string performs a whole-document edit.
        if (text.textStorage?.length ?? 0) > MarkdownInput.openingBytes, let scroll = text.enclosingScrollView {
            text = PreviewTextView(usingTextLayoutManager: true)
            configureTextView(in: scroll)
            scroll.contentView.scroll(to: .zero)
        }
        text.string = "Loading…"
        startWatching(url)
        load(url, initial: true, retries: 0, completion: handler)
    }
    override func viewDidDisappear() {
        super.viewDidDisappear()
        suspended = true; stopWatching()
    }
    override func viewDidAppear() {
        super.viewDidAppear()
        if suspended, let url = previewURL {
            suspended = false; startWatching(url); scheduleRefresh()
        }
    }
    deinit { watcher?.stop(); pendingRefresh?.cancel(); cancellation?.cancel() }

    private func stopWatching() {
        generation += 1; cancellation?.cancel(); cancellation = nil
        pendingRefresh?.cancel(); pendingRefresh = nil
        watcher?.stop(); watcher = nil
    }
    private func startWatching(_ url: URL) {
        watcher = FileWatcher(url: url) { [weak self] in self?.scheduleRefresh() }
    }
    private func scheduleRefresh() {
        generation += 1; cancellation?.cancel()
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, let url = self.previewURL else { return }
            self.load(url, initial: false, retries: 3, completion: nil)
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150), execute: work)
    }
    private func load(_ url: URL, initial: Bool, retries: Int, completion: ((Error?) -> Void)?) {
        generation += 1; let current = generation
        cancellation?.cancel()
        let token = Cancellation(); cancellation = token
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<NSAttributedString?, Error>
            var original = ""
            var opening: NSAttributedString?
            var sentReady = false
            do {
                try token.check()
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                var data = try file.read(upToCount: MarkdownInput.openingBytes + 1) ?? Data()
                if initial && data.count > MarkdownInput.openingBytes,
                   let prefix = try MarkdownInput.renderOpening(data, token: token) {
                    opening = prefix
                    DispatchQueue.main.sync {
                        guard let self, self.generation == current else { return }
                        self.setContent(prefix, preservePosition: false)
                        completion?(nil)
                        sentReady = true
                    }
                }
                while data.count <= MarkdownInput.limit {
                    try token.check()
                    let chunk = try file.read(upToCount: min(1 << 20, MarkdownInput.limit + 1 - data.count)) ?? Data()
                    if chunk.isEmpty { break }
                    data.append(chunk)
                }
                try token.check()
                guard data.count <= MarkdownInput.limit else { throw MarkdownInputError.tooLarge }
                guard let decoded = String(data: data, encoding: .utf8) else { throw MarkdownInputError.invalidUTF8 }
                original = decoded
                // Render here too: it is the costly step and must not block the main thread.
                if let doc = try MarkdownInput.parse(data) {
                    try token.check()
                    let renderer = MarkdownRenderer(doc, cancellation: token)
                    let output: NSAttributedString
                    if sentReady {
                        output = try renderer.render { batch in
                            self?.publish(batch, replacing: opening, current: current, token: token)
                            opening = nil
                        }
                    } else { output = try renderer.render() }
                    if doc.failed { throw MarkdownInputError.parse }
                    result = .success(output)
                } else { result = .success(nil) }
            } catch { result = .failure(error) }
            let source = original
            let progressive = sentReady, installedFullOutput = sentReady && opening == nil
            DispatchQueue.main.async {
                defer { if !progressive { completion?(nil) } }
                guard let self = self, self.generation == current else { return }
                switch result {
                case .success(let output):
                    if !initial && output == nil && retries > 0 {
                        self.retry(url, current: current, retries: retries - 1); return
                    }
                    self.source = source
                    self.rendered = output ?? NSAttributedString(string: "This file is empty.")
                    self.mode.isEnabled = true
                    self.mode.setEnabled(true, forSegment: 1)
                    if !installedFullOutput {
                        self.display(preservePosition: !initial || progressive)
                    }
                case .failure(let error):
                    if !initial && retries > 0 { self.retry(url, current: current, retries: retries - 1); return }
                    if initial || error is MarkdownInputError {
                        self.mode.isEnabled = false; self.rendered = nil; self.source = ""
                        self.text.string = "Unable to preview this file: \(error.localizedDescription)"
                    }
                }
            }
        }
    }
    private func retry(_ url: URL, current: Int, retries: Int) {
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == current else { return }
            self.load(url, initial: false, retries: retries, completion: nil)
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200), execute: work)
    }
    // Called by the rendering worker. Keep at most one storage edit outstanding.
    private func publish(_ batch: NSAttributedString, replacing opening: NSAttributedString?, current: Int, token: Cancellation) {
        var start = 0, replace = opening != nil
        if let opening, batch.length >= opening.length,
           batch.attributedSubstring(from: NSRange(location: 0, length: opening.length)).isEqual(to: opening) {
            start = opening.length
            replace = false
        }
        while start < batch.length && !token.isCancelled {
            var end = min(start + MarkdownRenderer.batchLength, batch.length)
            if end < batch.length && CFStringIsSurrogateLowCharacter((batch.string as NSString).character(at: end)) { end += 1 }
            let piece = batch.attributedSubstring(from: NSRange(location: start, length: end - start))
            DispatchQueue.main.sync {
                guard generation == current else { return }
                if replace { setContent(piece, preservePosition: true) }
                else { text.textStorage?.append(piece) }
            }
            replace = false
            start = end
        }
    }
    private func setContent(_ content: NSAttributedString, preservePosition: Bool) {
        let selected = text.selectedRange()
        let origin = text.enclosingScrollView?.contentView.bounds.origin
        // Replacing long content in place costs time quadratic in its attribute runs
        // (2 s for the Bible); emptying the storage first makes it linear.
        if let storage = text.textStorage {
            storage.beginEditing()
            storage.deleteCharacters(in: NSRange(location: 0, length: storage.length))
            storage.append(content)
            storage.endEditing()
        }
        if preservePosition {
            let length = content.length
            let location = min(selected.location, length)
            text.setSelectedRange(NSRange(location: location, length: min(selected.length, length - location)))
            if let scroll = text.enclosingScrollView, let origin = origin {
                var bounds = scroll.contentView.bounds; bounds.origin = origin
                scroll.contentView.scroll(to: scroll.contentView.constrainBoundsRect(bounds).origin)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
    }
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL, let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return true }
        NSWorkspace.shared.open(url)
        return true
    }
}
