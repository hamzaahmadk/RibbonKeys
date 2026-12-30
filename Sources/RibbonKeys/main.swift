import AppKit
import RibbonKeysCore
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var engine: Engine!
    private var running = false
    private let settings = SettingsModel()
    private var settingsWindow: NSWindow?
    private static let hideIconKey = "hideMenuBarIcon"
    private var logHandle: FileHandle?
    private let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/RibbonKeys")

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "option", accessibilityDescription: "RibbonKeys")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        status.isVisible = !UserDefaults.standard.bool(forKey: Self.hideIconKey)
        NSApp.mainMenu = keyboardMenu()

        engine = Engine(keymap: loadKeymap())
        if UserDefaults.standard.bool(forKey: "diagnosticLog") { openLog() }
        engine.log = { [weak self] line in
            self?.logHandle?.write(Data("\(Date().formatted(.iso8601)) \(line)\n".utf8))
        }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        connectSettings()
        checkPermission()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkPermission() }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Follows the permission both ways: starts when granted, lets go when removed.
    private func checkPermission() {
        let trusted = AXIsProcessTrusted()
        status.button?.appearsDisabled = !trusted
        if settingsWindow?.isVisible == true { refreshSettings() }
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

    // MARK: Settings

    /// Opening the app while it's already running, from Spotlight or Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func openSettings() {
        refreshSettings()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: settings)))
            window.title = "RibbonKeys Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.collectionBehavior = .moveToActiveSpace
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless() // macOS may decline to activate the app
    }

    private func connectSettings() {
        settings.setEnabled = { [weak self] on in self?.engine.enabled = on; self?.refreshSettings() }
        settings.setOpenAtLogin = { [weak self] on in self?.setLogin(on) }
        settings.setShowIcon = { [weak self] on in
            UserDefaults.standard.set(!on, forKey: Self.hideIconKey)
            self?.status.isVisible = on
            self?.refreshSettings()
        }
        settings.allowAccess = { [weak self] in self?.openPrivacy() }
        settings.customize = { [weak self] in self?.customize() }
        settings.reload = { [weak self] in self?.reload() }
        settings.quit = { [weak self] in self?.quit() }
    }

    private func refreshSettings() {
        settings.trusted = AXIsProcessTrusted()
        settings.enabled = engine.enabled
        settings.openAtLogin = SMAppService.mainApp.status == .enabled
        settings.showIcon = !UserDefaults.standard.bool(forKey: Self.hideIconKey)
    }

    /// Never shown, but it makes the usual shortcuts work in the settings window.
    private func keyboardMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        menu.addItem(withTitle: "Quit RibbonKeys", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let main = NSMenu()
        main.addItem(withTitle: "RibbonKeys", action: nil, keyEquivalent: "").submenu = menu
        return main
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
        add(menu, "Settings…", #selector(openSettings))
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
    @objc private func toggleLogin() { setLogin(SMAppService.mainApp.status != .enabled) }
    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSAlert(error: error).runModal() }
        refreshSettings()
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
