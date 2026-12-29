import Foundation

/// Mirrors Office's own KeyTips state so we know which menu a dropdown belongs to.
/// It has no side effects: callers feed it input and act on the returned decision.
public struct KeyTipSession {
    public enum Decision: Equatable {
        case pass            // let the app have the key
        case hold            // the menu is still opening; keep the key for it
        case choose(Character) // run this item of the open menu
        case back            // leave the submenu
    }

    public var keymap: Keymap
    public var app = ""
    public private(set) var armed = false
    public private(set) var path = ""
    public private(set) var held: [Character] = []
    public private(set) var lastKey: TimeInterval = 0
    /// Keys offered by each open menu, outermost first.
    public private(set) var menus: [(path: String, keys: Set<Character>)] = []
    private var awaitingMenu = false
    private var pendingDigit: Character?
    private var optionAlone = false

    /// A dropdown opening later than this after the last key wasn't opened by KeyTips.
    static let menuDelay: TimeInterval = 2
    /// Labels are on screen by this long after a key, if KeyTips are active at all.
    static let labelDelay: TimeInterval = 0.8

    public init(keymap: Keymap) { self.keymap = keymap }

    // MARK: Option

    public mutating func optionDown(otherModifiers: Bool) { optionAlone = !otherModifiers }

    /// Only a clean press and release counts, so Alt+Enter and Alt+letter never arm.
    /// `tipsShowing` is whether Office's labels are on screen right now.
    public mutating func optionUp(tipsShowing: Bool = false, now: TimeInterval = 0) {
        guard optionAlone else { return }
        optionAlone = false
        guard menus.isEmpty else { return }
        // Office turns KeyTips off on a second press. Labels take a moment to
        // appear, so a quick double press counts too.
        let turnsOff = tipsShowing || (armed && path.isEmpty && now - lastKey < Self.labelDelay)
        reset()
        armed = !turnsOff
        lastKey = now
    }

    /// Mouse clicks, other modifiers and app switches all end the sequence.
    public mutating func interrupt() {
        optionAlone = false
        if menus.isEmpty { reset() }
    }

    public mutating func reset() {
        armed = false
        path = ""
        held = []
        menus = []
        awaitingMenu = false
        pendingDigit = nil
        optionAlone = false
    }

    // MARK: Keys

    public mutating func key(_ c: Character?, isEscape: Bool = false, now: TimeInterval,
                             tipsShowing: () -> Bool = { true }) -> Decision {
        optionAlone = false
        let key = c.flatMap { $0.uppercased().first }.flatMap { Keymap.isKey($0) ? $0 : nil }

        if awaitingMenu {
            guard let key else { return .pass }
            if menus.isEmpty, held.isEmpty, key.isNumber, pendingDigit != nil {
                pendingDigit = nil // the user typed the digit themselves
                path.append(key)
                lastKey = now
                return .pass
            }
            held.append(key)
            return .hold
        }
        if let menu = menus.last {
            if isEscape { return menus.count > 1 ? .back : .pass }
            guard let key, menu.keys.contains(key) else { return .pass }
            return .choose(key)
        }
        guard armed else { return .pass }
        if now - lastKey > Self.labelDelay, !tipsShowing() { reset() } // KeyTips ended without us
        guard armed, let key else {
            reset()
            return .pass
        }
        path.append(key)
        lastKey = now
        let windowsPath = keymap.canonical(app: app, path: path)
        pendingDigit = path.last?.isNumber == true ? nil : keymap.digit(app: app, path: windowsPath)
        awaitingMenu = pendingDigit != nil || keymap.isMenu(app: app, path: windowsPath)
        return .pass
    }

    /// Call when no menu has opened yet: returns the digit to send, once.
    public mutating func takeDigit() -> Character? {
        guard awaitingMenu, menus.isEmpty, let digit = pendingDigit else { return nil }
        pendingDigit = nil
        path.append(digit)
        return digit
    }

    /// False when the path runs a command, so there is no menu to wait for.
    public var leadsToMenu: Bool {
        !menus.isEmpty || keymap.isMenu(app: app, path: keymap.canonical(app: app, path: path))
    }

    // MARK: Menus

    public func expectsMenu(now: TimeInterval) -> Bool {
        !menus.isEmpty || (armed && !path.isEmpty && now - lastKey < Self.menuDelay)
    }

    /// Returns a key typed before the menu appeared, if there is one.
    public mutating func menuOpened(path: String, keys: Set<Character>) -> Character? {
        menus.append((path, keys))
        pendingDigit = nil
        awaitingMenu = false
        guard let first = held.first, keys.contains(first) else {
            held = []
            return nil
        }
        held.removeFirst()
        return first
    }

    public mutating func closeMenus(downTo count: Int) {
        guard menus.count > count else { return }
        menus.removeLast(menus.count - count)
        if menus.isEmpty { reset() }
    }

    public mutating func enteringSubmenu() { awaitingMenu = true }

    /// The expected menu never came. Returns held keys so they can be handed back.
    public mutating func giveUpWaiting() -> [Character] {
        guard awaitingMenu else { return [] }
        let keys = held
        held = []
        awaitingMenu = false
        if menus.isEmpty { reset() }
        return keys
    }

    public var isAwaitingMenu: Bool { awaitingMenu }
}
