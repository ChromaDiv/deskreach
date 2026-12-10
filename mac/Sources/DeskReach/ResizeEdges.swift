import AppKit

/// Resize handles on the phone screen's visible edges, for when the frame is hidden: macOS only offers
/// resizing at the window's real edge, 8 pt out in see-through space. Sides, bottom and the bottom corners;
/// the top isn't needed (hovering there brings the frame back, with its normal edges). Each handle is 6 pt
/// outside the screen and 2 pt inside, so taps and swipes near the screen's edge still reach the phone.
final class ResizeEdges: NSView {
    enum Edge { case left, right, bottom, bottomLeft, bottomRight }

    var active: () -> Bool = { false }
    var screen: () -> NSRect = { .zero }      // the phone screen, in this view's coordinates
    var resize: (Edge, NSRect, CGPoint) -> Void = { _, _, _ in } // edge, window frame at drag start, pointer moved

    private var dragging: (edge: Edge, frame: NSRect, start: CGPoint)?

    private func edge(at p: NSPoint) -> Edge? {
        guard active() else { return nil }
        let s = screen(), outside: CGFloat = 6, inside: CGFloat = 2, corner: CGFloat = 18
        let band = s.insetBy(dx: -outside, dy: -outside)
        guard band.contains(p), !s.insetBy(dx: inside, dy: inside).contains(p), p.y < s.maxY - corner else { return nil }
        let left = p.x < s.minX + inside, right = p.x > s.maxX - inside, bottom = p.y < s.minY + inside
        let nearLeft = p.x < s.minX + corner, nearRight = p.x > s.maxX - corner, nearBottom = p.y < s.minY + corner
        if (bottom && nearLeft) || (left && nearBottom) { return .bottomLeft }
        if (bottom && nearRight) || (right && nearBottom) { return .bottomRight }
        if left { return .left }
        if right { return .right }
        if bottom { return .bottom }
        return nil
    }

    // Only the handles take the pointer; everywhere else clicks go through to the phone screen.
    override func hitTest(_ p: NSPoint) -> NSView? {
        edge(at: convert(p, from: superview)) != nil ? self : nil
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }

    private var showingCursor = false

    override func mouseMoved(with e: NSEvent) {
        guard dragging == nil else { return }
        if let edge = edge(at: convert(e.locationInWindow, from: nil)) {
            cursor(for: edge).set()
            showingCursor = true
        } else if showingCursor {
            NSCursor.arrow.set()
            showingCursor = false
        }
    }

    override func mouseExited(with e: NSEvent) {
        if showingCursor, dragging == nil { NSCursor.arrow.set(); showingCursor = false }
    }

    override func mouseDown(with e: NSEvent) {
        guard let edge = edge(at: convert(e.locationInWindow, from: nil)), let w = window else { return }
        dragging = (edge, w.frame, NSEvent.mouseLocation)
    }

    override func mouseDragged(with e: NSEvent) {
        guard let d = dragging else { return }
        let p = NSEvent.mouseLocation
        resize(d.edge, d.frame, CGPoint(x: p.x - d.start.x, y: p.y - d.start.y))
        cursor(for: d.edge).set()
    }

    override func mouseUp(with e: NSEvent) { dragging = nil }

    private func cursor(for edge: Edge) -> NSCursor {
        switch edge {
        case .left, .right: return .resizeLeftRight
        case .bottom: return .resizeUpDown
        case .bottomLeft, .bottomRight:
            guard #available(macOS 15, *) else { return .crosshair } // diagonal resize cursors came in macOS 15
            return NSCursor.frameResize(position: edge == .bottomLeft ? .bottomLeft : .bottomRight, directions: .all)
        }
    }
}
