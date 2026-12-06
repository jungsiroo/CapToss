import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = TrayModel()
    private var notch: NotchController!
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch = NotchController(model: model)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "tray.and.arrow.up", accessibilityDescription: "CapToss")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        model.onSettings = { [weak self] in
            guard let self else { return }
            let m = NSMenu()
            self.populate(m)
            m.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        model.onCustomHost = { [weak self] in self?.customHost() }
        Clipboard.sweepTemp()
        // There is no Dock icon or window, so show the tray once to make it obvious where the app lives.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.notch.open(makeKey: false, hold: 4) }
    }

    /// Opening the app again (Finder, Launchpad, Spotlight) while it runs: show the tray.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notch.open(makeKey: true, hold: 4)
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) { populate(menu) }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()

        let current = Settings.host.isEmpty ? L("none", "선택 안 됨") : Settings.host
        let hostItem = NSMenuItem(title: L("Host: \(current)", "호스트: \(current)"), action: nil, keyEquivalent: "")
        let hostMenu = NSMenu()
        for h in SSHConfig.hosts() {
            let i = NSMenuItem(title: h, action: #selector(pickHost(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = h
            i.state = h == Settings.host ? .on : .off
            hostMenu.addItem(i)
        }
        if hostMenu.numberOfItems > 0 { hostMenu.addItem(.separator()) }
        hostMenu.addItem(item(L("Other… (user@host or alias)", "직접 입력… (user@host 또는 별칭)"), #selector(customHost)))
        hostItem.submenu = hostMenu
        menu.addItem(hostItem)

        menu.addItem(item(L("Remote folder: \(Settings.remoteDir)…", "원격 폴더: \(Settings.remoteDir)…"), #selector(editRemoteDir)))

        let cleanItem = NSMenuItem(title: L("Auto-clean uploads", "업로드 자동 정리"), action: nil, keyEquivalent: "")
        let cleanMenu = NSMenu()
        let options = [(L("Never", "안 함"), 0), (L("Older than 1 day", "1일 지난 것"), 1),
                       (L("Older than 7 days", "7일 지난 것"), 7), (L("Older than 30 days", "30일 지난 것"), 30)]
        for (title, days) in options {
            let i = NSMenuItem(title: title, action: #selector(pickClean(_:)), keyEquivalent: "")
            i.target = self
            i.tag = days
            i.state = days == Settings.cleanDays ? .on : .off
            cleanMenu.addItem(i)
        }
        cleanItem.submenu = cleanMenu
        menu.addItem(cleanItem)

        menu.addItem(item(L("Test connection", "연결 테스트"), #selector(testConnection)))
        menu.addItem(.separator())
        let login = item(L("Launch at login", "로그인 시 실행"), #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Quit CapToss", "CapToss 종료"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func pickHost(_ sender: NSMenuItem) {
        if let h = sender.representedObject as? String { model.select(host: h) }
    }

    @objc private func pickClean(_ sender: NSMenuItem) { Settings.cleanDays = sender.tag }

    @objc private func customHost() {
        if let v = prompt(title: L("SSH host", "SSH 호스트"),
                          info: L("Anything that works as `ssh <this>` in your terminal.",
                                  "터미널에서 `ssh <이것>` 으로 접속되는 이름을 넣으세요."),
                          value: Settings.host), !v.isEmpty {
            model.select(host: v)
        }
    }

    @objc private func editRemoteDir() {
        if let v = prompt(title: L("Remote folder", "원격 폴더"),
                          info: L("Created if missing. Start with ~/ for the remote home.",
                                  "없으면 자동 생성됩니다. ~/ 로 시작하면 원격 홈 기준."),
                          value: Settings.remoteDir), !v.isEmpty {
            Settings.remoteDir = v
            model.remoteDir = v
        }
    }

    @objc private func testConnection() {
        let host = Settings.host
        DispatchQueue.global().async {
            let result = Uploader.test(host: host)
            DispatchQueue.main.async {
                let a = NSAlert()
                switch result {
                case .success(let who):
                    a.messageText = L("Connected", "연결 성공")
                    a.informativeText = who
                case .failure(let e):
                    a.alertStyle = .warning
                    a.messageText = L("Connection failed: \(host)", "연결 실패: \(host)")
                    a.informativeText = e.message
                }
                NSApp.activate(ignoringOtherApps: true)
                a.runModal()
            }
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert(error: error)
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }

    private func prompt(title: String, info: String, value: String) -> String? {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = value
        a.accessoryView = field
        a.addButton(withTitle: L("OK", "확인"))
        a.addButton(withTitle: L("Cancel", "취소"))
        a.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespaces)
    }
}
