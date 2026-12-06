import AppKit

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let label = NSTextField(wrappingLabelWithString: "Mausmark Preview\nVersion \(version)\n\nPreview Markdown files in Finder by selecting a file and pressing Space.\n\nEnable Mausmark Preview in System Settings → General → Login Items & Extensions → Quick Look.")
        label.font = .systemFont(ofSize: 15)
        label.frame = NSRect(x: 24, y: 24, width: 432, height: 200)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 248), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Mausmark Preview"
        window.contentView?.addSubview(label)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
