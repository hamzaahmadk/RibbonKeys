import Foundation

/// Windows letters for dropdown items: app -> key path that opens the menu -> item title -> key.
/// Example: excel / "WF" / "Freeze Top Row" -> "R".
public struct Keymap {
    public typealias Menus = [String: [String: String]]
    private var apps: [String: Menus] = [:]

    public init() {}

    public init(json: Data) throws {
        for (app, menus) in try JSONDecoder().decode([String: Menus].self, from: json) {
            merge(app: app, menus: menus)
        }
    }

    /// Entries in `other` win over existing ones.
    public mutating func merge(_ other: Keymap) {
        for (app, menus) in other.apps { merge(app: app, menus: menus) }
    }

    private mutating func merge(app: String, menus: Menus) {
        for (path, items) in menus {
            // A menu can be listed without items just so its path is known.
            if apps[app]?[path.uppercased()] == nil { apps[app, default: [:]][path.uppercased()] = [:] }
            for (title, key) in items {
                apps[app, default: [:]][path.uppercased(), default: [:]][Self.normalize(title)] = key.uppercased()
            }
        }
    }

    public func isMenu(app: String, path: String) -> Bool { path != Self.digits && apps[app]?[path] != nil }

    /// True when `path` leads to a known menu but isn't one itself.
    public func isPrefix(app: String, path: String) -> Bool {
        apps[app]?.keys.contains { $0.hasPrefix(path) && $0 != path } ?? false
    }

    /// The Windows path for keys typed in Office for Mac, which adds keys in two cases:
    /// a collapsed group ("HZCO" is "HO") and a digit that tells twins apart ("AV1" is "AV").
    public func canonical(app: String, path: String) -> String {
        if isKnown(app: app, path: path) { return path }
        var candidates: [String] = []
        let chars = Array(path)
        if chars.count > 3, chars[1] == "Z" { candidates.append(String(chars[0]) + String(chars[3...])) }
        for c in [path] + candidates where c.last?.isNumber == true { candidates.append(String(c.dropLast())) }
        return candidates.first { isKnown(app: app, path: $0) } ?? path
    }

    private func isKnown(app: String, path: String) -> Bool {
        isMenu(app: app, path: path) || digit(app: app, path: path) != nil
    }

    /// The digit Office for Mac wants after a path that is complete on Windows.
    public func digit(app: String, path: String) -> Character? {
        apps[app]?[Self.digits]?[path.lowercased()]?.first
    }
    private static let digits = "*"

    /// Keeps only what identifies a title, so spelling and punctuation differences don't matter.
    public static func normalize(_ title: String) -> String {
        title.lowercased()
            .replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "colour", with: "color")
            .replacingOccurrences(of: "centre", with: "center")
            .replacingOccurrences(of: "anticlockwise", with: "counterclockwise")
            .filter { $0.isLetter || $0.isNumber || $0 == "%" }
    }

    /// One key per title (nil for blanks). Windows letters come first; anything unmapped
    /// gets the first free letter of its own title, then any free letter or digit.
    ///
    /// Disabled items only get a key if Windows gives them one, because section headings
    /// look exactly like disabled items.
    public func assignKeys(app: String, path: String, titles: [String], enabled: [Bool]? = nil) -> [Character?] {
        let known = apps[app]?[path] ?? [:]
        var result = [Character?](repeating: nil, count: titles.count)
        var used = Set<Character>()
        let normalized = titles.map(Self.normalize)

        for (i, title) in normalized.enumerated() {
            if let key = known[title]?.first, used.insert(key).inserted { result[i] = key }
        }
        for (i, title) in titles.enumerated()
        where result[i] == nil && !normalized[i].isEmpty && enabled?[i] != false {
            let initials = title.split(separator: " ").compactMap(\.first)
            let candidates = (initials + Array(title)).map { Character($0.uppercased()) }
                + Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ123456789")
            if let key = candidates.first(where: { Self.isKey($0) && !used.contains($0) }) {
                used.insert(key)
                result[i] = key
            }
        }
        return result
    }

    public static func isKey(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber)
    }
}
