import AppKit
import ApplicationServices
import RibbonKeysCore

/// Watches Office's dropdown menus and the keyboard, and joins the two.
/// Everything except AXPress runs on the main thread.
final class Engine {
    static let apps = [
        "com.microsoft.Excel": "excel",
        "com.microsoft.Word": "word",
        "com.microsoft.Powerpoint": "powerpoint",
    ]
    private static let ownEvent: Int64 = 0x52_4B_45_59 // marks events we post ourselves
    private static let holdLimit: TimeInterval = 1.5
    private static let galleryLimit = 20
    private static let digitDelay: TimeInterval = 0.45

    private struct Item {
        let element: AXUIElement
        let title: String
        let key: Character
        let enabled: Bool
        let hasSubmenu: Bool
        let frame: CGRect
    }
    private struct OpenMenu {
        let element: AXUIElement
        let items: [Item]
    }

    var enabled = true {
        didSet {
            clear()
            if !enabled { closeTap() } else if !session.app.isEmpty { openTap() }
        }
    }
    var log: (String) -> Void = { _ in }

    private var session: KeyTipSession
    private var open: [OpenMenu] = []
    private var submenuPath: String?
    private let overlay = Overlay()
    private let presses = DispatchQueue(label: "press", attributes: .concurrent)
    private var tap: CFMachPort?
    private var tapRestarts = 0
    private var activation: NSObjectProtocol?
    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var watchdog: Timer?
    private var generation = 0
    private var tipsSeen = false // since the last Option press

    init(keymap: Keymap) { session = KeyTipSession(keymap: keymap) }

    func use(_ keymap: Keymap) { session.keymap = keymap }

    // MARK: Lifecycle

    /// Call once Accessibility permission is granted.
    func start() {
        guard activation == nil else { return }
        // Applies to every request, so a busy Office can't stall the keyboard.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.activate(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        activate(NSWorkspace.shared.frontmostApplication)
    }

    /// Call as soon as permission is lost.
    func stop() {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        activate(nil)
    }

    // The tap sits in the path of every key press and click on the Mac. If permission is
    // removed while one exists, all input freezes. So it exists only while Office is in
    // front (never in System Settings) and is destroyed, not paused, everywhere else.

    private func openTap() {
        guard tap == nil, enabled, AXIsProcessTrusted() else { return }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                Unmanaged<Engine>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return log("no event tap") }
        self.tap = tap
        tapRestarts = 0
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    private func closeTap() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap) // also removes its run loop source
        self.tap = nil
    }

    private func activate(_ app: NSRunningApplication?) {
        clear()
        guard let app, let id = app.bundleIdentifier, let name = Self.apps[id] else {
            session.app = ""
            closeTap()
            return
        }
        session.app = name
        openTap()
        if app.processIdentifier != observedPID || observer == nil { observe(app.processIdentifier) }
    }

    private func observe(_ pid: pid_t) {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        var created: AXObserver?
        let status = AXObserverCreate(pid, { _, element, name, info in
            let engine = Unmanaged<Engine>.fromOpaque(info!).takeUnretainedValue()
            if name as String == kAXMenuOpenedNotification { engine.menuOpened(element) } else { engine.menuClosed(element) }
        }, &created)
        guard status == .success, let created else { return log("observer failed: \(status.rawValue)") }
        let app = AXUIElementCreateApplication(pid)
        let me = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXMenuOpenedNotification, kAXMenuClosedNotification] {
            let result = AXObserverAddNotification(created, app, name as CFString, me)
            if result != .success {
                log("\(name) not available: \(result.rawValue)")
                // Office is still starting up.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    if self.observer == nil, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                        self.observe(pid)
                    }
                }
                return
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        observedPID = pid
    }

    private func clear() {
        generation += 1
        session.reset()
        open = []
        submenuPath = nil
        overlay.hide(downTo: 0)
        watchdog?.invalidate()
        watchdog = nil
    }

    // MARK: Keyboard

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            clear()
            tapRestarts += 1
            // Never fight macOS over this: without permission, or if it keeps happening,
            // let go. The next switch to an Office app tries again.
            if AXIsProcessTrusted(), tapRestarts <= 3, let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                log("released the keyboard")
                closeTap()
            }
            return pass
        }
        guard enabled, !session.app.isEmpty,
              event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent else { return pass }

        let others: CGEventFlags = [.maskCommand, .maskControl, .maskShift]
        switch type {
        case .flagsChanged:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == 58 || code == 61 {
                if event.flags.contains(.maskAlternate) {
                    session.optionDown(otherModifiers: !event.flags.isDisjoint(with: others))
                } else {
                    session.optionUp(tipsShowing: tipsShowing(), now: ProcessInfo.processInfo.systemUptime)
                    tipsSeen = false
                    if session.armed { watchForTips(until: ProcessInfo.processInfo.systemUptime + 1) }
                }
            } else if !event.flags.isDisjoint(with: [.maskCommand, .maskControl]) {
                session.interrupt()
            }
            return pass
        case .keyDown:
            return handleKey(event) ? nil : pass
        default:
            session.interrupt()
            return pass
        }
    }

    /// Returns true when the key was ours and Office should not see it.
    private func handleKey(_ event: CGEvent) -> Bool {
        if !event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) {
            session.interrupt()
            return false
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return session.isAwaitingMenu }

        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        let character = String(utf16CodeUnits: chars, count: length).first
        let isEscape = event.getIntegerValueField(.keyboardEventKeycode) == 53
        let wasWaiting = session.isAwaitingMenu

        switch session.key(character, isEscape: isEscape, now: ProcessInfo.processInfo.systemUptime,
                            tipsShowing: tipsShowing) {
        case .pass:
            if !wasWaiting && session.isAwaitingMenu { limitWait() }
            return false
        case .hold:
            return true
        case .choose(let key):
            DispatchQueue.main.async { self.choose(key) }
            return true
        case .back:
            post(keyCode: 123) // Left arrow closes just the submenu
            return true
        }
    }

    /// Sends the extra digit Office for Mac may want, and if the menu still never
    /// appears, gives the held keys back so nothing typed is lost.
    private func limitWait() {
        generation += 1
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.digitDelay) { [self] in
            // Without proof that KeyTips are up, a digit could land in the document.
            guard mine == generation, tipsSeen, let digit = session.takeDigit() else { return }
            log("added \(digit) for \(session.path)")
            post(text: digit)
            if !session.leadsToMenu { giveUp() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdLimit) { [self] in
            if mine == generation { giveUp() }
        }
    }

    private func giveUp() {
        submenuPath = nil
        for key in session.giveUpWaiting() { post(text: key) }
    }

    /// Office draws each KeyTip label as its own small floating window.
    private func tipsShowing() -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let windows = list as? [[String: Any]] ?? []
        let shown = windows.contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == observedPID,
                  w[kCGWindowLayer as String] as? Int == 3,
                  let b = w[kCGWindowBounds as String] as? [String: Double],
                  let height = b["Height"], let width = b["Width"] else { return false }
            return (18...30).contains(height) && width < 60
        }
        if shown { tipsSeen = true }
        return shown
    }

    /// Fast typists can outrun the labels, so look for them between keys as well.
    private func watchForTips(until end: TimeInterval) {
        guard session.armed, !tipsSeen, ProcessInfo.processInfo.systemUptime < end, !tipsShowing() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { self.watchForTips(until: end) }
    }

    private func post(keyCode: CGKeyCode, text: Character? = nil) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down) else { continue }
            if let text {
                let units = Array(String(text).lowercased().utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: Self.ownEvent)
            event.post(tap: .cgSessionEventTap)
        }
    }
    private func post(text: Character) { post(keyCode: 0, text: text) }

    // MARK: Menus

    private func menuOpened(_ menu: AXUIElement) {
        guard enabled, session.expectsMenu(now: ProcessInfo.processInfo.systemUptime) else { return }
        // The menu bar has its own keyboard handling.
        if let parent = AX.parent(menu), AX.string(parent, kAXRoleAttribute) == kAXMenuBarItemRole { return }
        label(menu, generation: generation, attempt: 0)
    }

    private func label(_ menu: AXUIElement, generation started: Int, attempt: Int) {
        guard started == generation || attempt == 0 else { return }
        let elements = AX.children(menu)
        let menuFrame = AX.frame(menu) ?? .zero
        // Office fills some menus just after opening them.
        if elements.isEmpty || menuFrame.height < 4 {
            guard attempt < 12 else { return log("menu stayed empty") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                self.label(menu, generation: started, attempt: attempt + 1)
            }
            return
        }

        let path = submenuPath ?? hoveredSubmenuPath(menu)
            ?? session.keymap.canonical(app: session.app, path: session.path)
        submenuPath = nil
        var found: [(element: AXUIElement, title: String, enabled: Bool, submenu: Bool, autoKey: Bool)] = []
        for element in elements {
            let children = AX.children(element)
            let submenu = children.contains { AX.string($0, kAXRoleAttribute) == kAXMenuRole }
            if !children.isEmpty && !submenu {
                let choices = AX.galleryChoices(element)
                log("gallery \(path), \(choices.count) choices\n" + AX.outline(element).prefix(60).joined(separator: "\n"))
                if !choices.isEmpty {
                    // Letters on a wall of colors or shapes would only be noise.
                    let few = choices.count <= Self.galleryLimit
                    found += choices.map { ($0, AX.label($0), AX.bool($0, kAXEnabledAttribute) ?? true, false, few) }
                    continue
                }
            }
            found.append((element, AX.label(element), AX.bool(element, kAXEnabledAttribute) ?? false, submenu, true))
        }
        // Some choices carry their description on a second line.
        let titles = found.map { $0.title.split(whereSeparator: \.isNewline).first.map(String.init) ?? "" }
        let keys = session.keymap.assignKeys(app: session.app, path: path, titles: titles,
                                             enabled: found.map { $0.enabled && $0.autoKey })
        var items: [Item] = []
        for (i, entry) in found.enumerated() {
            guard let key = keys[i], let frame = AX.frame(entry.element) else { continue }
            items.append(Item(element: entry.element, title: titles[i], key: key, enabled: entry.enabled,
                              hasSubmenu: entry.submenu, frame: frame))
        }
        log("menu \(session.app) \(path): " + items.map {
            "\($0.key)=\($0.title)\($0.enabled ? "" : " (off)")\($0.hasSubmenu ? " >" : "")"
        }.joined(separator: "; "))

        generation += 1 // cancels the hold limit
        open.append(OpenMenu(element: menu, items: items))
        let visible = items.filter { menuFrame.insetBy(dx: -2, dy: -2).contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        overlay.show(visible.map { Badge(key: $0.key, itemFrame: $0.frame, enabled: $0.enabled) }, within: menuFrame)
        startWatchdog()
        if let early = session.menuOpened(path: path, keys: Set(items.map(\.key))) { choose(early) }
    }

    /// The path of a submenu opened with the arrows or mouse rather than its key.
    private func hoveredSubmenuPath(_ menu: AXUIElement) -> String? {
        guard let parent = AX.parent(menu), let last = open.last, let path = session.menus.last?.path,
              let item = last.items.first(where: { CFEqual($0.element, parent) }) else { return nil }
        return path + String(item.key)
    }

    private func menuClosed(_ menu: AXUIElement) {
        guard let index = open.firstIndex(where: { CFEqual($0.element, menu) }) else { return }
        close(downTo: index)
    }

    private func close(downTo count: Int) {
        guard open.count > count else { return }
        open.removeLast(open.count - count)
        overlay.hide(downTo: count)
        session.closeMenus(downTo: count)
        if open.isEmpty { clear() }
    }

    /// Office can drop a menu without a "closed" notice; keys must not stay captured.
    private func startWatchdog() {
        guard watchdog == nil else { return }
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            guard let self, let dead = self.open.firstIndex(where: { !AX.isAlive($0.element) }) else { return }
            self.close(downTo: dead)
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// For gallery choices that only respond to the mouse. Puts the pointer back afterwards.
    private static func click(_ frame: CGRect) {
        let home = CGEvent(source: nil)?.location
        let point = CGPoint(x: frame.midX, y: frame.midY)
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.setIntegerValueField(.eventSourceUserData, value: ownEvent)
            event?.post(tap: .cgSessionEventTap)
        }
        if let home { CGWarpMouseCursorPosition(home) }
    }

    private func choose(_ key: Character) {
        guard let item = open.last?.items.first(where: { $0.key == key }), let path = session.menus.last?.path else { return }
        guard item.enabled else { return NSSound.beep() }
        if item.hasSubmenu {
            submenuPath = path + String(key)
            session.enteringSubmenu()
            limitWait()
        } else {
            clear()
        }
        // Can block until a dialog it opens is closed, so never on the main thread.
        presses.async { [log] in
            let result = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
            DispatchQueue.main.async {
                log("press \(item.title): \(result.rawValue)")
                if result == .actionUnsupported || result == .attributeUnsupported { Self.click(item.frame) }
            }
        }
    }
}
