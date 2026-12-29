import AppKit

struct Badge {
    let key: Character
    let itemFrame: CGRect // top-left-origin screen coordinates
    let enabled: Bool
}

/// Draws key labels over a menu. Never takes focus or clicks.
final class Overlay {
    private var panels: [NSPanel] = []

    func show(_ badges: [Badge], within menuFrame: CGRect) {
        let panel = NSPanel(contentRect: Self.flip(menuFrame), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver // above menus
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let view = BadgeView(frame: CGRect(origin: .zero, size: menuFrame.size))
        view.badges = badges.map {
            Badge(key: $0.key, itemFrame: $0.itemFrame.offsetBy(dx: -menuFrame.minX, dy: -menuFrame.minY),
                  enabled: $0.enabled)
        }
        panel.contentView = view
        panel.orderFrontRegardless()
        panels.append(panel)
    }

    func hide(downTo count: Int) {
        while panels.count > count { panels.removeLast().orderOut(nil) }
    }

    /// Accessibility measures from the top of the primary screen, AppKit from its bottom.
    private static func flip(_ r: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
    }
}

private final class BadgeView: NSView {
    var badges: [Badge] = []
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        for badge in badges {
            let text = NSAttributedString(string: String(badge.key), attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(badge.enabled ? 1 : 0.5),
            ])
            let size = text.size()
            // Over the item's icon, where Windows puts them, so titles stay readable.
            let box = CGRect(x: badge.itemFrame.minX + 7, y: badge.itemFrame.midY - 8,
                             width: max(16, size.width + 8), height: 16)
            NSColor(white: 0.28, alpha: badge.enabled ? 1 : 0.6).setFill()
            let shape = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            shape.fill()
            NSColor(white: 0.6, alpha: 0.8).setStroke()
            shape.lineWidth = 0.5
            shape.stroke()
            text.draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
        }
    }
}
