import AppKit
import SwiftUI

/// Invisible strip over the notch: hovering or dragging into it opens the tray.
final class HotZoneView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onDragEnter: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragEnter?()
        return .copy
    }
}

/// Hosts the SwiftUI tray and acts as the drop target (only inside the visible tray shape).
final class DropView: NSView {
    var model: TrayModel!
    var activeRect = NSRect.zero

    private func inside(_ sender: NSDraggingInfo) -> Bool {
        activeRect.contains(convert(sender.draggingLocation, from: nil))
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let hit = inside(sender)
        if model.dragging != hit { model.dragging = hit }
        return hit ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { model.dragging = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { model.dragging = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model.dragging = false
        guard inside(sender) else { return false }
        let pb = sender.draggingPasteboard
        let urls = Clipboard.fileURLs(pb)
        if !urls.isEmpty { model.send(urls); return true }

        // File promises (e.g. the floating screenshot thumbnail, Photos, Mail).
        if let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
           !receivers.isEmpty {
            let dest = Clipboard.freshTempDir()
            let queue = OperationQueue()
            for r in receivers {
                r.receivePromisedFiles(atDestination: dest, options: [:], operationQueue: queue) { url, error in
                    guard error == nil else { return }
                    DispatchQueue.main.async { self.model.send([url]) }
                }
            }
            return true
        }

        let files = Clipboard.files(from: pb) // raw image data
        if !files.isEmpty { model.send(files); return true }
        return false
    }
}

final class TrayPanel: NSPanel {
    var onPaste: (() -> Void)?
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            onPaste?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class NotchController {
    let model: TrayModel
    private var hotZone: NSPanel!
    private var tray: TrayPanel!
    private var dropView: DropView!
    private var hosting: NSView?
    private var pollTimer: Timer?
    private var outsideTicks = 0
    private var hoverWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?

    private var notchRect = NSRect.zero   // hot zone, screen coords
    private var openRect = NSRect.zero    // visible tray when open, screen coords
    private let margin: CGFloat = 44      // room for shadow + spring overshoot

    init(model: TrayModel) {
        self.model = model
        buildWindows()
        layout()
        model.onBatchFinished = { [weak self] ok in self?.batchFinished(ok) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.hideNow()
            self?.layout()
        }
    }

    // MARK: Geometry

    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func layout() {
        guard let screen = targetScreen() else { return }
        let f = screen.frame
        let top = screen.safeAreaInsets.top
        var hasNotch = false
        if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            let w = f.width - l.width - r.width
            if w > 40 {
                notchRect = NSRect(x: f.minX + l.width, y: f.maxY - top, width: w, height: top)
                hasNotch = true
            }
        }
        if !hasNotch {
            // No notch (external display): a thin strip at the top centre.
            notchRect = NSRect(x: f.midX - 110, y: f.maxY - 4, width: 220, height: 4)
        }
        let metrics = NotchMetrics(notch: notchRect.size, hasNotch: hasNotch)
        let open = metrics.open
        openRect = NSRect(x: notchRect.midX - open.width / 2, y: f.maxY - open.height, width: open.width, height: open.height)
        let windowRect = NSRect(x: openRect.minX - margin, y: openRect.minY - margin,
                                width: openRect.width + 2 * margin, height: openRect.height + margin)

        hotZone.setFrame(notchRect, display: true)
        hotZone.contentView?.layer?.backgroundColor =
            (hasNotch ? NSColor.black : NSColor.black.withAlphaComponent(0.02)).cgColor
        hotZone.orderFrontRegardless()

        tray.setFrame(windowRect, display: false)
        hosting?.removeFromSuperview()
        let hv = NSHostingView(rootView: NotchRootView(model: model, metrics: metrics))
        dropView.frame = NSRect(origin: .zero, size: windowRect.size)
        hv.frame = dropView.bounds
        hv.autoresizingMask = [.width, .height]
        dropView.addSubview(hv)
        dropView.activeRect = NSRect(x: margin, y: margin, width: openRect.width, height: openRect.height)
        hosting = hv
    }

    private func makePanel<T: NSPanel>(_ type: T.Type, levelOffset: Int) -> T {
        let p = T(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + levelOffset)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        return p
    }

    private func buildWindows() {
        let dragTypes = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
            + [.fileURL, .png, .tiff]

        hotZone = makePanel(NSPanel.self, levelOffset: 2)
        let hz = HotZoneView()
        hz.wantsLayer = true
        hz.registerForDraggedTypes(dragTypes)
        hz.onEnter = { [weak self] in self?.scheduleHoverOpen() }
        hz.onExit = { [weak self] in self?.hoverWork?.cancel() }
        hz.onDragEnter = { [weak self] in self?.open(makeKey: false) }
        hotZone.contentView = hz

        tray = makePanel(TrayPanel.self, levelOffset: 3)
        tray.onPaste = { [weak self] in self?.model.pasteClipboard() }
        tray.onCancel = { [weak self] in self?.close() }
        dropView = DropView()
        dropView.model = model
        dropView.registerForDraggedTypes(dragTypes)
        tray.contentView = dropView
    }

    // MARK: Open / peek / close

    private func scheduleHoverOpen() {
        hoverWork?.cancel()
        // Small dwell so sweeping the pointer across the menu bar doesn't pop the tray.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.notchRect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) else { return }
            self.open(makeKey: true)
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)
    }

    /// `hold`: keep the tray open this long even if the pointer is elsewhere (used when the
    /// app is launched or re-opened from Finder, where there is no hover to keep it open).
    func open(makeKey: Bool, hold: TimeInterval = 0) {
        peekWork?.cancel()
        tray.ignoresMouseEvents = false
        if model.phase == .open {
            if makeKey { tray.makeKey() }
            outsideTicks = min(outsideTicks, -Int(hold / 0.08))
            return
        }
        outsideTicks = -Int(hold / 0.08)
        model.refresh()
        if makeKey { tray.makeKeyAndOrderFront(nil) } else { tray.orderFrontRegardless() }
        // Next tick, so SwiftUI animates from the notch-sized state it has just rendered.
        DispatchQueue.main.async { self.model.phase = .open }
        pollTimer?.invalidate()
        // Default run-loop mode on purpose: paused while a menu is tracking, so menus keep the tray open.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        if openRect.insetBy(dx: -14, dy: -14).contains(NSEvent.mouseLocation) {
            outsideTicks = 0
        } else {
            outsideTicks += 1
            if outsideTicks >= 5 { close() }
        }
    }

    func close() {
        guard model.phase != .closed else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        peekWork?.cancel()
        model.dragging = false
        model.phase = .closed
        tray.ignoresMouseEvents = true // let the hot zone underneath see the pointer again
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.model.phase == .closed else { return }
            self.tray.orderOut(nil) // key focus returns to the app the user was in
        }
    }

    private func hideNow() {
        pollTimer?.invalidate()
        pollTimer = nil
        peekWork?.cancel()
        model.phase = .closed
        tray.orderOut(nil)
    }

    /// A batch finished: haptic tick, and if the tray is already closed, peek out to say so.
    private func batchFinished(_ ok: Bool) {
        NSHapticFeedbackManager.defaultPerformer.perform(ok ? .levelChange : .generic, performanceTime: .now)
        guard model.phase == .closed else { return }
        tray.ignoresMouseEvents = true
        tray.orderFrontRegardless()
        DispatchQueue.main.async { self.model.phase = .peek }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.phase == .peek else { return }
            self.close()
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }
}
