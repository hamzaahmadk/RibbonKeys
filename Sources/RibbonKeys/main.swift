import AppKit
import RibbonKeysCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var engine: Engine!
    private var running = false
    private var logHandle: FileHandle?
    private let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/RibbonKeys")

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "option", accessibilityDescription: "RibbonKeys")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        engine = Engine(keymap: loadKeymap())
        if UserDefaults.standard.bool(forKey: "diagnosticLog") { openLog() }
        engine.log = { [weak self] line in
            self?.logHandle?.write(Data("\(Date().formatted(.iso8601)) \(line)\n".utf8))
        }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        checkPermission()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkPermission() }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Follows the permission both ways: starts when granted, lets go when removed.
    private func checkPermission() {
        let trusted = AXIsProcessTrusted()
        status.button?.appearsDisabled = !trusted
        guard trusted != running else { return }
        running = trusted
        if trusted { engine.start() } else { engine.stop() }
        engine.log(trusted ? "started" : "permission removed")
    }

    /// The bundled map, with the user's own file on top.
    private func loadKeymap() -> Keymap {
        var map = Keymap()
        if let url = Bundle.main.url(forResource: "keymaps", withExtension: "json"),
           let bundled = try? Keymap(json: Data(contentsOf: url)) { map = bundled }
        let custom = folder.appendingPathComponent("keymaps.json")
        if let data = try? Data(contentsOf: custom) {
            do { map.merge(try Keymap(json: data)) } catch {
                let alert = NSAlert()
                alert.messageText = "Your custom shortcuts couldn't be read"
                alert.informativeText = "\(custom.path)\n\n\(error.localizedDescription)"
                alert.runModal()
            }
        }
        return map
    }

    /// Records menu titles and the keys that led to them. Never typed text.
    private func openLog() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("diagnostic.log")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        logHandle = try? FileHandle(forWritingTo: url)
        _ = try? logHandle?.seekToEnd()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !running {
            add(menu, "Allow Accessibility Access…", #selector(openPrivacy))
            menu.addItem(.separator())
        }
        add(menu, "Enabled", #selector(toggleEnabled)).state = engine.enabled ? .on : .off
        add(menu, "Open at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(menu, "Customize Shortcuts…", #selector(customize))
        add(menu, "Reload Shortcuts", #selector(reload))
        menu.addItem(.separator())
        add(menu, "Quit RibbonKeys", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func toggleEnabled() { engine.enabled.toggle() }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
    @objc private func customize() {
        let file = folder.appendingPathComponent("keymaps.json")
        if !FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data("{\n  \"excel\": {\n    \"WF\": { \"Freeze Panes\": \"F\" }\n  }\n}\n".utf8).write(to: file)
        }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
    @objc private func reload() { engine.use(loadKeymap()) }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
