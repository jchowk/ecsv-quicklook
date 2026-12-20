// Host app for the ECSV Quick Look extension. Its only jobs are to carry the extension
// and to declare the .ecsv file type (UTI org.astropy.ecsv) to Launch Services.
// Launching it shows a short status window.
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!

    func applicationDidFinishLaunching(_ note: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 170),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "ECSV Quick Look"
        let text = NSTextField(wrappingLabelWithString: """
        The ECSV Quick Look extension is installed.

        Select any .ecsv file in Finder and press Space to preview it. \
        If previews do not appear, check System Settings › General › Login Items & Extensions › Quick Look.
        """)
        text.frame = NSRect(x: 20, y: 20, width: 420, height: 130)
        window.contentView?.addSubview(text)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
