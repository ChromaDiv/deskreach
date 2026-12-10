import AppKit

/// A title-bar button in the style of iPhone Mirroring's: a grey icon that brightens on hover, with a soft
/// pill fading in behind it, and a brighter pill while pressed.
final class BarButton: NSButton {
    static let size = NSSize(width: 36, height: 26)
    private let pill = CALayer()
    private var hovering = false { didSet { refresh() } }
    private var pressing = false { didSet { refresh() } }

    convenience init(symbol: String, label: String, target: AnyObject, action: Selector) {
        self.init(frame: NSRect(origin: .zero, size: Self.size))
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        self.target = target
        self.action = action
        toolTip = label
        setAccessibilityLabel(label)
        isBordered = false
        imagePosition = .imageOnly
        focusRingType = .none
        wantsLayer = true
        pill.cornerRadius = Self.size.height / 2
        layer?.insertSublayer(pill, at: 0)
        widthAnchor.constraint(equalToConstant: Self.size.width).isActive = true
        heightAnchor.constraint(equalToConstant: Self.size.height).isActive = true
        hovering = ProcessInfo.processInfo.environment["DR_SHOW_HOVER"] == "1" // debug: show every hover background
        refresh()
    }

    override func layout() {
        super.layout()
        // A fixed-size pill centred on the icon, whatever height the bar's layout gives the button, so every
        // button's hover background is the same shape.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pill.frame = NSRect(x: (bounds.width - Self.size.width) / 2, y: (bounds.height - Self.size.height) / 2,
                            width: Self.size.width, height: Self.size.height)
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }

    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func mouseDown(with e: NSEvent) {
        pressing = true
        super.mouseDown(with: e) // runs until the button is released
        pressing = false
    }

    private func refresh() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(pressing ? 0.05 : 0.15)
        pill.backgroundColor = NSColor(white: 1, alpha: pressing ? 0.24 : hovering ? 0.13 : 0).cgColor
        CATransaction.commit()
        contentTintColor = NSColor(white: 1, alpha: hovering || pressing ? 0.95 : 0.62)
    }
}
