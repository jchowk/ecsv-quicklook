// Render an HTML file to PNG with WebKit (used to make README screenshots).
// Usage: swift tools/snapshot_html.swift in.html out.png [width] [height] [dark]
import AppKit
import WebKit

let a = CommandLine.arguments
let input = URL(fileURLWithPath: a[1]), output = URL(fileURLWithPath: a[2])
let w = a.count > 3 ? Double(a[3])! : 1100, h = a.count > 4 ? Double(a[4])! : 760
let dark = a.count > 5 && a[5] == "dark"

final class Snapper: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            webView.takeSnapshot(with: nil) { image, error in
                guard let image, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                    print("snapshot failed: \(String(describing: error))"); exit(1)
                }
                try! png.write(to: output)
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: w, height: h))
window.contentView = web
let snapper = Snapper()
web.navigationDelegate = snapper
web.loadFileURL(input, allowingReadAccessTo: input.deletingLastPathComponent())
app.run()
