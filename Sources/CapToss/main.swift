import AppKit
import SwiftUI

// CLI mode for scripts/testing:
//   CapToss --send <file-or-folder>… [--host <host>]
//   CapToss --paste [--host <host>]     uploads the image/file on the clipboard
var argv = CommandLine.arguments
if let i = argv.firstIndex(of: "--paste") {
    let files = Clipboard.files(from: NSPasteboard.general)
    if files.isEmpty {
        FileHandle.standardError.write("clipboard has no image or file\n".data(using: .utf8)!)
        exit(1)
    }
    argv.replaceSubrange(i...i, with: ["--send"] + files.map(\.path))
}
if let i = argv.firstIndex(of: "--send") {
    var host = Settings.host
    var paths = Array(argv[(i + 1)...])
    if let h = paths.firstIndex(of: "--host"), h + 1 < paths.count {
        host = paths[h + 1]
        paths.removeSubrange(h...(h + 1))
    }
    var failed = false
    for (n, p) in paths.enumerated() {
        do {
            print(try Uploader.upload(local: URL(fileURLWithPath: p), index: n, host: host,
                                      dir: Settings.remoteDir, cleanDays: Settings.cleanDays))
        } catch {
            FileHandle.standardError.write("\(p): \(error.localizedDescription)\n".data(using: .utf8)!)
            failed = true
        }
    }
    exit(failed ? 1 : 0)
}

let app = NSApplication.shared

// Debug: render the notch UI offscreen. CapToss --snapshot <out.png> [open|empty|nohost|drag|peek]
if let i = argv.firstIndex(of: "--snapshot"), i + 1 < argv.count {
    let state = i + 2 < argv.count ? argv[i + 2] : "open"
    let m = TrayModel()
    m.hosts = ["dev-box", "gpu-server", "staging"]
    m.host = state == "nohost" ? "" : "dev-box"
    m.remoteDir = "/tmp/captoss"
    m.phase = state == "peek" ? .peek : .open
    m.dragging = state == "drag"
    if state == "open" || state == "drag" || state == "peek" {
        m.items = [TossItem(name: "shot.png", thumb: nil, state: .done("/tmp/captoss/ct-1206-160244-shot.png")),
                   TossItem(name: "dataset.zip", thumb: NSWorkspace.shared.icon(for: .zip), state: .uploading),
                   TossItem(name: "notes.txt", thumb: nil, state: .failed("Connection timed out"))]
        m.notice = "Path copied — ⌘V in your terminal"
    } else {
        m.clipboardSummary = "Image 2880×1864"
    }
    let metrics = NotchMetrics(notch: CGSize(width: 185, height: 34), hasNotch: true)
    let size = CGSize(width: metrics.open.width + 88, height: metrics.open.height + 44)
    let root = NotchRootView(model: m, metrics: metrics)
        .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing))
    let v = NSHostingView(rootView: root)
    v.frame = NSRect(origin: .zero, size: size)
    let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    w.contentView = v
    v.layoutSubtreeIfNeeded()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: argv[i + 1]))
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
