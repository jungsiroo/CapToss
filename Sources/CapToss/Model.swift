import AppKit
import ImageIO

struct TossItem: Identifiable {
    enum State { case uploading, done(String), failed(String) }
    let id = UUID()
    let name: String
    var thumb: NSImage?
    var state: State
}

enum NotchPhase { case closed, peek, open }

final class TrayModel: ObservableObject {
    @Published var phase: NotchPhase = .closed
    @Published var host = Settings.host
    @Published var remoteDir = Settings.remoteDir
    @Published var hosts: [String] = []
    @Published var items: [TossItem] = []
    @Published var clipboardSummary: String?
    @Published var dragging = false
    @Published var notice: String?
    @Published var noticeIsError = false
    @Published var copiedID: UUID?

    /// Set by the app: show the settings menu / react to a finished batch (peek + haptic).
    var onSettings: (() -> Void)?
    var onCustomHost: (() -> Void)?
    var onBatchFinished: ((_ success: Bool) -> Void)?

    var isUploading: Bool {
        items.contains { if case .uploading = $0.state { return true } else { return false } }
    }

    func refresh() {
        host = Settings.host
        remoteDir = Settings.remoteDir
        hosts = SSHConfig.hosts()
        clipboardSummary = Clipboard.summary(NSPasteboard.general)
        if !isUploading { notice = nil }
    }

    func select(host h: String) {
        Settings.host = h
        host = h
        notice = nil
    }

    func pasteClipboard() {
        let urls = Clipboard.files(from: NSPasteboard.general)
        if urls.isEmpty {
            say(L("No image or file on the clipboard", "클립보드에 이미지나 파일이 없어요"), error: true)
        } else {
            send(urls)
        }
    }

    func send(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !host.isEmpty else {
            say(L("Pick a host first", "먼저 보낼 호스트를 골라주세요"), error: true)
            return
        }
        say(L("Sending to \(host)…", "\(host)(으)로 보내는 중…"))
        let batch = urls.map { TossItem(name: $0.lastPathComponent, thumb: nil, state: .uploading) }
        items.insert(contentsOf: batch, at: 0)
        if items.count > 3 { items.removeLast(items.count - 3) }
        let host = self.host, dir = Settings.remoteDir, days = Settings.cleanDays
        DispatchQueue.global(qos: .userInitiated).async {
            var paths: [String] = []
            var lastError: String?
            for (i, url) in urls.enumerated() {
                let id = batch[i].id
                let thumb = Thumb.make(url)
                DispatchQueue.main.async { self.update(id) { $0.thumb = thumb } }
                let state: TossItem.State
                do {
                    let p = try Uploader.upload(local: url, index: i, host: host, dir: dir, cleanDays: days)
                    paths.append(p)
                    state = .done(p)
                } catch {
                    lastError = error.localizedDescription
                    state = .failed(error.localizedDescription)
                }
                DispatchQueue.main.async { self.update(id) { $0.state = state } }
            }
            DispatchQueue.main.async {
                if paths.isEmpty {
                    self.say(lastError ?? L("Upload failed", "전송 실패"), error: true)
                } else {
                    self.copy(paths.map(Self.shellQuote).joined(separator: " "))
                }
                self.onBatchFinished?(!paths.isEmpty)
            }
        }
    }

    private func update(_ id: UUID, _ change: (inout TossItem) -> Void) {
        if let k = items.firstIndex(where: { $0.id == id }) { change(&items[k]) }
    }

    private func say(_ text: String, error: Bool = false) {
        notice = text
        noticeIsError = error
    }

    func copy(_ text: String, from id: UUID? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        clipboardSummary = nil
        say(L("Path copied — ⌘V in your terminal", "경로 복사됨 — 터미널에서 ⌘V"))
        if let id {
            copiedID = id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                if self?.copiedID == id { self?.copiedID = nil }
            }
        }
    }

    static func shellQuote(_ s: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-/")
        if s.unicodeScalars.allSatisfy(safe.contains) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum Thumb {
    static func make(_ url: URL) -> NSImage {
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 96,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
            return NSImage(cgImage: cg, size: .zero)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

enum Clipboard {
    static let tempRoot: URL = {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("captoss", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static func freshTempDir() -> URL {
        let u = tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func fileURLs(_ pb: NSPasteboard) -> [URL] {
        (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    static func pngData(_ pb: NSPasteboard) -> Data? {
        if let d = pb.data(forType: .png) { return d }
        if let d = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: d) {
            return rep.representation(using: .png, properties: [:])
        }
        return nil
    }

    /// Files on the pasteboard; raw image data (e.g. a ⌃⇧⌘4 screenshot) is written to a temp PNG.
    static func files(from pb: NSPasteboard) -> [URL] {
        let urls = fileURLs(pb)
        if !urls.isEmpty { return urls }
        if let png = pngData(pb) {
            let u = freshTempDir().appendingPathComponent("shot.png")
            if (try? png.write(to: u)) != nil { return [u] }
        }
        return []
    }

    static func summary(_ pb: NSPasteboard) -> String? {
        let urls = fileURLs(pb)
        if urls.count == 1 { return urls[0].lastPathComponent }
        if urls.count > 1 { return L("\(urls.count) files", "파일 \(urls.count)개") }
        let types = pb.types ?? []
        if types.contains(.png) || types.contains(.tiff) {
            if let d = pb.data(forType: .png) ?? pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: d) {
                return L("Image", "이미지") + " \(rep.pixelsWide)×\(rep.pixelsHigh)"
            }
            return L("Image", "이미지")
        }
        return nil
    }

    /// Remove local temp copies older than a day.
    static func sweepTemp() {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-86400)
        for u in (try? fm.contentsOfDirectory(at: tempRoot, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if let d = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d < cutoff {
                try? fm.removeItem(at: u)
            }
        }
    }
}
