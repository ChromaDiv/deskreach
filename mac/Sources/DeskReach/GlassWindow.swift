import AppKit
import SwiftUI

/// A DeskReach glass window: no title strip, a translucent frosted backdrop edge to edge (SwiftUI content with
/// Liquid Glass cards sits on top), movable by its background. Used by the connection and pairing windows.
func glassWindow<Content: View>(title: String, size: NSSize, closableOnly: Bool = false, content: Content) -> NSWindow {
    var style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
    if !closableOnly { style.insert(.miniaturizable) }
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
    w.title = title
    w.titlebarAppearsTransparent = true
    w.titleVisibility = .hidden
    w.isMovableByWindowBackground = true
    w.isOpaque = false
    w.backgroundColor = .clear
    w.isReleasedWhenClosed = false
    let glass = NSVisualEffectView()
    glass.material = .hudWindow // translucent: the wallpaper shows through softly
    glass.blendingMode = .behindWindow
    glass.state = .active
    let host = NSHostingView(rootView: content)
    host.frame = glass.bounds
    host.autoresizingMask = [.width, .height]
    glass.addSubview(host)
    w.contentView = glass
    w.center()
    return w
}

/// The soft jade glow behind a glass window's header.
struct JadeGlow: View {
    var body: some View {
        Circle().fill(Brand.jade).frame(width: 280).offset(x: -90, y: -150)
            .blur(radius: 80)
            .opacity(0.22)
            .allowsHitTesting(false)
    }
}
