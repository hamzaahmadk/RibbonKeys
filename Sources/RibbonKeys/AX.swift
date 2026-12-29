import ApplicationServices

/// Small typed helpers over the Accessibility C API.
enum AX {
    static func value(_ e: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attribute as CFString, &out) == .success ? out : nil
    }
    static func string(_ e: AXUIElement, _ attribute: String) -> String? { value(e, attribute) as? String }
    static func bool(_ e: AXUIElement, _ attribute: String) -> Bool? { value(e, attribute) as? Bool }
    static func children(_ e: AXUIElement) -> [AXUIElement] {
        value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    static func parent(_ e: AXUIElement) -> AXUIElement? {
        guard let v = value(e, kAXParentAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    /// Top-left-origin screen coordinates.
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = value(e, kAXPositionAttribute), let s = value(e, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
    /// Items drawn by Office itself have no title, only text somewhere inside.
    static func label(_ e: AXUIElement) -> String {
        for attribute in [kAXTitleAttribute, kAXDescriptionAttribute] {
            if let s = string(e, attribute), !s.isEmpty { return s }
        }
        for child in children(e) where string(child, kAXRoleAttribute) != kAXMenuRole {
            if let s = string(child, kAXValueAttribute), !s.isEmpty { return s }
            let s = label(child)
            if !s.isEmpty { return s }
        }
        return ""
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var names: CFArray?
        return AXUIElementCopyActionNames(e, &names) == .success ? names as? [String] ?? [] : []
    }

    /// The choices inside a picture gallery, which Office puts in a single menu item.
    static func galleryChoices(_ e: AXUIElement, depth: Int = 0) -> [AXUIElement] {
        guard depth < 8 else { return [] }
        let inner = children(e).filter { string($0, kAXRoleAttribute) != kAXMenuRole }
            .flatMap { galleryChoices($0, depth: depth + 1) }
        if !inner.isEmpty || depth == 0 { return inner }
        guard let size = frame(e)?.size, size.width > 4, size.height > 4, !label(e).isEmpty else { return [] }
        let role = string(e, kAXRoleAttribute) ?? ""
        let choice = actions(e).contains(kAXPressAction)
            || [kAXButtonRole, kAXCellRole, kAXRadioButtonRole, kAXCheckBoxRole].contains(role)
        return choice ? [e] : []
    }

    /// One line per element, for the diagnostic log.
    static func outline(_ e: AXUIElement, depth: Int = 0) -> [String] {
        guard depth < 8 else { return [] }
        let f = frame(e) ?? .zero
        let text = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
            .map { string(e, $0) ?? "-" }.joined(separator: " / ")
        let line = String(repeating: "  ", count: depth) + "\(string(e, kAXRoleAttribute) ?? "?") [\(text)] "
            + "\(Int(f.width))x\(Int(f.height)) \(actions(e).joined(separator: ","))"
        return [line] + children(e).prefix(12).flatMap { outline($0, depth: depth + 1) }
    }

    static func isAlive(_ e: AXUIElement) -> Bool { string(e, kAXRoleAttribute) != nil }
}
