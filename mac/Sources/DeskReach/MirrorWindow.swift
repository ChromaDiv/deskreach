import AppKit
import QuartzCore
import Network
import Combine
import SwiftUI

/// A phone-shaped window in the style of iPhone Mirroring: the phone screen with rounded corners inside a
/// frosted frame, with a top bar (window buttons left, Android buttons right). Frame and bar fade away when
/// the pointer leaves the top bar, leaving only the phone screen. The bar drags the window; the screen
/// itself (status bar included) stays fully touchable.
final class MirrorWindowController: NSObject, NSWindowDelegate {
    static let bar: CGFloat = 39   // top bar height (measured against iPhone Mirroring)
    static let edge: CGFloat = 8   // frame width at the sides and bottom

    private(set) var device: Device
    private let finder: DeviceFinder
    private var watch: AnyCancellable?
    private var session = 0 // bumped on every (re)connect, so callbacks from an older connection are ignored
    let window: NSWindow
    private let video = VideoView()
    private let connectingModel = ConnectingModel()
    private lazy var connecting = NSHostingView(rootView: ConnectingView(model: connectingModel))
    private let frame = NSVisualEffectView() // the glass: a blur of what is behind the window
    private let tint = NSView()               // darkens the glass and draws its rim
    private let frameShape = CAShapeLayer() // the tint and rim
    private let glassMask = CAShapeLayer()  // the same outline, cutting the glass to shape
    private let grab = CAShapeLayer()       // an invisible (1% opaque) fill of the window shape: see below
    private let edges = ResizeEdges()
    private let barBox = NSView()           // the top bar's strip, holding the Android buttons
    private let barMask = CAShapeLayer()    // the same outline again, so the buttons show only where the bar is
    private let buttons = NSStackView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var conn: MirrorConnection?
    private var endpoint: NWEndpoint?
    private var server: Process?
    private var token: String? // set while connecting straight over Wi-Fi
    private var hoverTimer: Timer?
    private var shadowTimer: Timer?
    private var monitors: [Any] = []
    private var phoneScreenOff = false // the phone's own display turned off while mirroring
    private var screenButton: BarButton?
    private var chromeShown = true
    private var showingVideo = false
    var onClose: (() -> Void)?

    init(device: Device, finder: DeviceFinder) {
        self.device = device
        self.finder = finder
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = device.name
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear // outside the frame and screen, the window is see-through
        window.isMovableByWindowBackground = true
        window.acceptsMouseMovedEvents = true // so the bar can react to the pointer over this window at once
        window.isReleasedWhenClosed = false
        // Like iPhone Mirroring: no full screen and no zoom (a phone-shaped window can't fill a Mac display).
        window.collectionBehavior.insert(.fullScreenNone)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.minSize = NSSize(width: 270, height: 520) // narrowest width where the bar buttons still fit
        window.delegate = self

        let content = NSView()
        window.contentView = content
        // macOS passes clicks on fully see-through pixels to whatever is behind the window. With the frame
        // hidden, its margin would be see-through, so the edges and corners couldn't be grabbed to resize.
        // A 1%-opaque fill can't be seen but keeps them grabbable.
        content.wantsLayer = true
        grab.fillColor = NSColor(white: 0, alpha: 0.01).cgColor
        content.layer?.addSublayer(grab)
        // Glass like iPhone Mirroring's frame: the blurred background, darkened a little, with a soft light rim.
        frame.material = .hudWindow
        frame.blendingMode = .behindWindow
        frame.state = .active
        frame.appearance = NSAppearance(named: .darkAqua)
        frame.wantsLayer = true
        glassMask.fillColor = NSColor.black.cgColor
        frame.layer?.mask = glassMask
        content.addSubview(frame)
        tint.wantsLayer = true
        frameShape.fillColor = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 0.38).cgColor // light enough for the wallpaper's colour to come through, as on iPhone Mirroring
        frameShape.strokeColor = NSColor(white: 1, alpha: 0.16).cgColor
        frameShape.lineWidth = 1
        tint.layer?.addSublayer(frameShape)
        content.addSubview(tint)
        video.layer?.masksToBounds = true
        content.addSubview(video)
        // Until the first frame: the connecting screen, over the phone's screen area.
        connectingModel.title = device.name
        connecting.wantsLayer = true
        connecting.layer?.masksToBounds = true
        content.addSubview(connecting, positioned: .above, relativeTo: video)

        buttons.spacing = 8 // iPhone Mirroring spaces its bar buttons widely
        let screen = BarButton(symbol: "iphone", label: "Turn phone screen off", target: self, action: #selector(togglePhoneScreen))
        screenButton = screen
        buttons.addArrangedSubview(screen)
        for (symbol, label, key) in [("chevron.down", "Open or close notifications", Wire.Key.notifications),
                                     ("arrowtriangle.backward", "Back", .back), ("circle", "Home", .home),
                                     ("square", "Recent apps", .recents), ("", "App drawer", .apps)] {
            let b = symbol.isEmpty
                ? BarButton(icon: BarButton.appGrid, label: label, target: self, action: #selector(press(_:)))
                : BarButton(symbol: symbol, label: label, target: self, action: #selector(press(_:)))
            b.tag = Int(key.rawValue)
            buttons.addArrangedSubview(b)
        }
        // Resize handles on the screen's visible edges while the frame is hidden (above the screen view).
        edges.active = { [weak self] in self?.chromeShown == false }
        edges.screen = { [weak self] in self?.video.frame ?? .zero }
        edges.radius = { [weak self] in self?.video.layer?.cornerRadius ?? 0 }
        edges.resize = { [weak self] edge, start, moved in self?.resize(edge, from: start, moved: moved) }
        content.addSubview(edges)
        barBox.wantsLayer = true
        barMask.fillColor = NSColor.black.cgColor
        barBox.layer?.mask = barMask
        barBox.addSubview(buttons)
        content.addSubview(barBox)

        status.textColor = .secondaryLabelColor
        status.alignment = .center
        status.font = .systemFont(ofSize: 13)
        status.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(status)
        NSLayoutConstraint.activate([
            status.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -60),
        ])

        video.send = { [weak self] d in self?.conn?.send(d) }
        video.onTogglePhoneScreen = { [weak self] in self?.togglePhoneScreen() }
        video.onZoom = { [weak self] step in self?.zoom(step) }
        video.onPhoneSize = { [weak self] in self?.showPhoneSize() }
        video.onActualSize = { [weak self] in self.map { $0.place($0.defaultFrame()) } }
        video.onVideoSize = { [weak self] s in self?.fit(s) }
        video.onFirstFrame = { [weak self] in
            guard let self else { return }
            self.status.isHidden = true
            self.showingVideo = true
            // The phone's screen fades in through the connecting screen.
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.45
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.connecting.animator().alphaValue = 0
            }, completionHandler: {
                // Removed, not just hidden: a hidden SwiftUI view over the screen still swallowed the mouse
                // drags and releases after a click (taps and swipes became long presses).
                self.connecting.removeFromSuperview()
            })
        }
        fit(video.videoSize)
        window.center()
        // React to the pointer the moment it moves, over this app or any other.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in self?.checkHover(); return e } as Any)
        if let g = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in self?.checkHover() }) { monitors.append(g) }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkHover() } // the delayed hide
    }

    /// Places the frame, screen and buttons for the current window size.
    private func layout() {
        connecting.frame = video.frame
        connecting.layer?.cornerRadius = video.frame.width * 0.13
        let b = window.contentView!.bounds, e = Self.edge
        frame.frame = b
        tint.frame = b
        video.frame = NSRect(x: e, y: e, width: b.width - 2 * e, height: b.height - e - Self.bar)
        let radius = video.frame.width * 0.13 // phone-like screen corners
        video.layer?.cornerRadius = radius
        // Bottom corners concentric with the screen; top corners softer, so the window buttons sit inside them.
        CATransaction.begin()
        CATransaction.setDisableActions(true) // resizing the window must not animate the outline
        // A show/hide animation still running would be drawn for the old size: snap to the exact shape.
        [frameShape, glassMask, barMask].forEach { $0.removeAnimation(forKey: "path") }
        grab.path = fullFramePath
        edges.frame = b
        glassMask.frame = frame.bounds
        let path = chromeShown ? fullFramePath : screenFramePath
        frameShape.path = path
        glassMask.path = path
        barBox.frame = NSRect(x: 0, y: b.height - Self.bar, width: b.width, height: Self.bar)
        barMask.frame = barBox.bounds
        barMask.path = inBar(path)
        CATransaction.commit()
        window.standardWindowButton(.zoomButton)?.isEnabled = false // macOS turns it back on with focus changes
        // Traffic lights moved in from the rounded corner (AppKit puts them at x = 7, 27, 47).
        for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let button = window.standardWindowButton(kind) else { continue }
            // Centred 20 pt below the top, as on iPhone Mirroring's bar.
            button.setFrameOrigin(NSPoint(x: 18 + CGFloat(i) * 20, y: (button.superview?.bounds.height ?? 28) - 20 - button.frame.height / 2))
        }
        // Small windows: tighten the gaps, then narrow the buttons, so they never run into the window
        // buttons (which end at x = 72). minSize keeps the window wide enough for the tightest fit.
        let count = CGFloat(buttons.arrangedSubviews.count), room = b.width - 80 - 12
        let full = count * BarButton.size.width + (count - 1) * 8, tight = count * 28 + (count - 1) * 2
        let t = max(0, min(1, (room - tight) / (full - tight)))
        buttons.spacing = 2 + 6 * t
        buttons.arrangedSubviews.forEach { ($0 as? BarButton)?.width = 28 + (BarButton.size.width - 28) * t }
        buttons.layoutSubtreeIfNeeded()
        let size = buttons.fittingSize
        // Centred on the traffic lights, 20 pt below the top.
        buttons.frame = NSRect(x: b.width - size.width - 12, y: Self.bar - 20 - size.height / 2, width: size.width, height: size.height) // in barBox
    }

    /// A window-space outline moved into the bar strip's own coordinates.
    private func inBar(_ p: CGPath) -> CGPath {
        var t = CGAffineTransform(translationX: 0, y: -(window.contentView!.bounds.height - Self.bar))
        return p.copy(using: &t) ?? p
    }

    /// The frame's outline when shown: the whole window, with softer top corners so the window buttons fit.
    private var fullFramePath: CGPath {
        let b = window.contentView!.bounds
        return roundedRect(b.insetBy(dx: 0.5, dy: 0.5), top: 26, bottom: video.layer!.cornerRadius + Self.edge)
    }

    /// The frame's outline when hidden: shrunk to the phone screen's edge (behind the screen, so unseen).
    /// The bar grows out of the screen from here, as on iPhone Mirroring.
    private var screenFramePath: CGPath {
        let r = video.layer!.cornerRadius
        return roundedRect(video.frame, top: r, bottom: r)
    }

    private func roundedRect(_ r: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: bottom)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: top)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: top)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: bottom)
        p.closeSubpath()
        return p
    }

    /// Shows the frame and bar while the pointer is on the bar (above the phone screen), and hides them the
    /// moment it moves onto the screen or away (never while a mouse button is held), as iPhone Mirroring does (timed from a
    /// recording of it). Pointer moves are watched as they happen, in this app and others.
    private func checkHover() {
        guard window.isVisible else { return }
        let f = window.frame, p = NSEvent.mouseLocation
        let bar = NSRect(x: f.minX, y: f.maxY - Self.bar, width: f.width, height: Self.bar)
        // Never change mid-resize or mid-drag (the pointer often leaves the window while dragging an edge):
        // hiding then would shrink the frame while the window is changing size.
        if window.inLiveResize || NSEvent.pressedMouseButtons != 0 { return }
        let debugShow = ProcessInfo.processInfo.environment["DR_SHOW_HOVER"] == "1"
        setChrome(bar.contains(p) || !showingVideo || debugShow) // also kept up while connecting
    }

    private func setChrome(_ show: Bool) {
        guard show != chromeShown else { return }
        let from = frameShape.presentation()?.path ?? frameShape.path ?? screenFramePath // where the outline is right now
        chromeShown = show
        let glass: [NSView] = [frame, tint]
        let lights = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        if show { (glass + lights + [barBox]).forEach { $0.isHidden = false }; layout() } // AppKit may have moved the window buttons back
        // Measured from iPhone Mirroring: ~200 ms in, ~170 ms out, both easing out (fast start, soft finish).
        let duration = show ? 0.2 : 0.17
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            glass.forEach { $0.animator().alphaValue = show ? 1 : 0 }
        }, completionHandler: { [weak self] in
            guard let self, self.chromeShown == show else { return }
            if !show { (glass + lights + [self.barBox]).forEach { $0.isHidden = true } } // hidden buttons can't be clicked by accident
        })
        // The Android buttons need no fade: the bar's outline reveals them as it grows past (barMask below).
        // The window buttons belong to macOS and can't be cut to a shape, so they fade in just as the bar
        // reaches them, and out first when it leaves.
        if show {
            lights.forEach { $0.alphaValue = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + duration * 0.45) { [weak self] in
                guard self?.chromeShown == true else { return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = duration * 0.55
                    lights.forEach { $0.animator().alphaValue = 1 }
                }
            }
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = duration * 0.4
                lights.forEach { $0.animator().alphaValue = 0 }
            }
        }
        // The frame grows out from the screen's edge (or shrinks back into it), glass and rim together.
        let to = show ? fullFramePath : screenFramePath
        for (l, f, t) in [(frameShape, from, to), (glassMask, from, to), (barMask, inBar(from), inBar(to))] {
            let a = CABasicAnimation(keyPath: "path")
            a.fromValue = f
            a.toValue = t
            a.duration = duration
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.path = t
            l.add(a, forKey: "path")
        }
        // The window's shadow follows its visible shape; redraw it with every frame of the fade, so it fades
        // along instead of jumping when the fade ends.
        shadowTimer?.invalidate()
        let end = CACurrentMediaTime() + duration + 0.05
        shadowTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            self?.window.invalidateShadow()
            if CACurrentMediaTime() > end { t.invalidate() }
        }
    }

    func start() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(video)
        say("Connecting to \(device.name)…")
        // Cable plugged in or pulled out: move to the phone's best connection right away.
        watch = finder.$all.sink { [weak self] list in
            guard let self, let d = list.first(where: { $0.id == self.device.id }), d.serial != self.device.serial else { return }
            DispatchQueue.main.async { self.connect(to: d) }
        }
        connect(to: device)
    }

    /// (Re)connects over `d`'s connection, dropping any current one. The last frame stays on screen meanwhile.
    private func connect(to d: Device) {
        guard window.isVisible else { return }
        device = d
        session += 1
        conn?.close()
        conn = nil
        server?.terminate()
        server = nil
        let serial = device.serial, wireless = device.wireless, gen = session
        DispatchQueue.global().async {
            DeviceFinder.ensureInstalled(serial)
            DeviceFinder.stopServer(serial)
            let mm = DeviceFinder.screenWidthMM(serial)
            DispatchQueue.main.async { self.phoneWidthMM = mm ?? self.phoneWidthMM }
            // Over Wi-Fi, video goes straight from the phone to this Mac: adb's tunnel delivers it in bursts.
            let ip = wireless ? DeviceFinder.wifiIP(serial) : nil
            DispatchQueue.main.async {
                guard gen == self.session else { return }
                guard let ip else { return self.useTunnel() }
                self.token = String((0..<6).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
                self.endpoint = .hostPort(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: UInt16(DeviceFinder.serverPort))!)
                self.attempt(deadline: Date().addingTimeInterval(6))
            }
        }
    }

    /// Connects through `adb forward` (the cable, or when the Wi-Fi network blocks direct connections).
    private func useTunnel() {
        token = nil
        let serial = device.serial, gen = session
        DispatchQueue.global().async {
            DeviceFinder.stopServer(serial)
            let port = DeviceFinder.forward(serial)
            DispatchQueue.main.async {
                guard gen == self.session else { return }
                guard let port else { return self.say("Couldn't reach the phone. Check the cable or Wireless debugging, and allow debugging on the phone.") }
                self.server = nil
                self.endpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
                self.attempt(deadline: Date().addingTimeInterval(15))
            }
        }
    }

    /// Starts the server on the phone (it serves one connection, then exits) and connects, retrying while it starts.
    private func attempt(deadline: Date) {
        guard window.isVisible, let endpoint else { return }
        let gen = session
        if server?.isRunning != true { server = DeviceFinder.startServer(device.serial, token: token) }
        let c = MirrorConnection(endpoint: endpoint, code: token ?? "000000")
        let rate = RateControl(), wireless = device.wireless
        var first = true
        c.onPacket = { [weak self, weak c] t, pts, p in
            self?.video.handle(t, p)
            if first { // a new connection: put the phone's screen back the way it was chosen
                first = false
                DispatchQueue.main.async { if self?.phoneScreenOff == true { c?.send(Out.key(.screenOff)) } }
            }
            // Keyframes are big by nature; judging the network by them would cut quality for nothing.
            // Only on Wi-Fi: the cable has room for full quality, so a dip there would only cost sharpness.
            if t == .frame, wireless, let q = rate.frame(ptsMicros: pts, now: CACurrentMediaTime()) {
                c?.send(Out.quality(q))
                if ProcessInfo.processInfo.environment["DR_DEBUG"] == "1" { FileHandle.standardError.write(Data("quality \(q)%\n".utf8)) }
            }
        }
        c.onEnd = { [weak self] end in
            guard let self, gen == self.session else { return }
            if case .ended(true, _) = end { return self.reconnect() }
            if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if gen == self.session { self.attempt(deadline: deadline) } }
            } else if self.token != nil {
                self.useTunnel()
            } else if case .ended(_, let why) = end {
                self.say("Couldn't connect: \(why)\nClose this window and try again.")
            }
        }
        conn = c
        c.start()
    }

    /// The connection dropped (e.g. the cable was pulled): refresh the phone list and carry on over whatever
    /// connection is left; if the phone is gone entirely, keep checking until it's back or the window closes.
    private func reconnect() {
        let gen = session
        finder.poll { [weak self] in
            guard let self, gen == self.session, self.window.isVisible else { return }
            if let d = self.finder.device(self.device.id) { return self.connect(to: d) }
            self.say("Waiting for \(self.device.name)…")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if gen == self.session { self.reconnect() } }
        }
    }

    /// Turns the phone's own screen off (mirroring carries on) or back on. The phone turns it back on by
    /// itself when the session ends, or when its power button is pressed.
    @objc func togglePhoneScreen() {
        phoneScreenOff.toggle()
        conn?.send(Out.key(phoneScreenOff ? .screenOff : .screenOn))
        let label = phoneScreenOff ? "Turn phone screen on" : "Turn phone screen off"
        screenButton?.image = NSImage(systemSymbolName: phoneScreenOff ? "iphone.slash" : "iphone", accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        screenButton?.toolTip = label
        screenButton?.setAccessibilityLabel(label)
        window.makeFirstResponder(video)
    }

    @objc private func press(_ b: NSButton) {
        guard let k = Wire.Key(rawValue: UInt8(b.tag)) else { return }
        conn?.send(Out.key(k))
        window.makeFirstResponder(video) // keep typing going to the phone
    }

    private func say(_ s: String) {
        // Before the first frame, "Connecting…" belongs to the connecting screen; other messages show as text.
        if !showingVideo && s.hasPrefix("Connecting to") {
            connectingModel.caption = "Connecting to"
            connectingModel.title = device.name
            status.isHidden = true
            return
        }
        status.stringValue = s
        status.isHidden = false
        if !showingVideo { connectingModel.caption = ""; connectingModel.title = "" } // the message takes over
    }

    /// Sizes the window to the phone's shape, at most 85% of the screen's height, keeping the top edge in place.
    private func fit(_ size: CGSize) {
        let maxH = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        let h = min(maxH * 0.85, size.height + Self.bar + Self.edge)
        var f = window.frame
        let top = f.maxY
        f.size = NSSize(width: (h - Self.bar - Self.edge) * size.width / size.height + 2 * Self.edge, height: h)
        f.origin.y = top - f.height
        window.setFrame(f, display: true, animate: false)
        layout()
    }

    /// A drag on one of the screen-edge handles.
    private func resize(_ edge: ResizeEdges.Edge, from start: NSRect, moved d: CGPoint) {
        window.setFrame(Self.resized(edge, from: start, moved: d, video: video.videoSize, minWidth: window.minSize.width), display: true)
    }

    /// The window frame for a screen-edge handle drag: new size from the edge that moved (the phone's shape
    /// kept), with the top edge staying put, and the side opposite the dragged one too.
    static func resized(_ edge: ResizeEdges.Edge, from start: NSRect, moved d: CGPoint, video s: CGSize, minWidth: CGFloat) -> NSRect {
        func size(width w: CGFloat) -> NSSize { NSSize(width: w, height: (w - 2 * Self.edge) * s.height / s.width + Self.bar + Self.edge) }
        func size(height h: CGFloat) -> NSSize { NSSize(width: (h - Self.bar - Self.edge) * s.width / s.height + 2 * Self.edge, height: h) }
        var n: NSSize
        switch edge {
        case .right: n = size(width: start.width + d.x)
        case .left: n = size(width: start.width - d.x)
        case .bottom: n = size(height: start.height - d.y)
        // Corners: the size the sideways move asks for or the one the downward move asks for, whichever is
        // larger. Picking whichever move was bigger flip-flopped on diagonal drags and made the window jump.
        case .bottomRight:
            let a = size(width: start.width + d.x), b = size(height: start.height - d.y)
            n = a.width >= b.width ? a : b
        case .bottomLeft:
            let a = size(width: start.width - d.x), b = size(height: start.height - d.y)
            n = a.width >= b.width ? a : b
        }
        if n.width < minWidth { n = size(width: minWidth) }
        let x: CGFloat
        switch edge {
        case .left, .bottomLeft: x = start.maxX - n.width // right side stays
        case .bottom: x = start.midX - n.width / 2        // grows evenly from the middle
        default: x = start.minX                            // left side stays
        }
        return NSRect(x: x, y: start.maxY - n.height, width: n.width, height: n.height)
    }

    /// View ▸ Zoom In / Zoom Out (⌘+ / ⌘−): about 10% bigger or smaller per step, keeping the phone's shape,
    /// anchored at the top-left corner, no taller than the screen, no smaller than the minimum size.
    func zoom(_ step: Int) {
        // Grows from the top-left corner (down and right). place() then keeps it on screen: once the bottom
        // reaches the screen's bottom it grows upwards, and once the right side reaches the screen's edge it
        // grows to the left.
        let w = (window.frame.width - 2 * Self.edge) * (step > 0 ? 1.1 : 1 / 1.1)
        var r = frame(screenWidth: w)
        r.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - r.height)
        place(r)
    }

    private var phoneWidthMM: CGFloat? // the phone's real screen width, asked once per connection

    /// The window's frame for a phone screen `w` points wide, centred where the window is, kept on screen.
    private func frame(screenWidth w: CGFloat) -> NSRect {
        let s = video.videoSize, f = window.frame
        let n = NSSize(width: w + 2 * Self.edge, height: w * s.height / s.width + Self.bar + Self.edge)
        return NSRect(x: f.midX - n.width / 2, y: f.midY - n.height / 2, width: n.width, height: n.height)
    }

    /// Animates to `r`, kept within the screen, no smaller than the minimum and no taller than the screen.
    private func place(_ r: NSRect) {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        var r = r
        if r.width < window.minSize.width || r.height > visible.height {
            let s = video.videoSize
            let w = r.width < window.minSize.width ? window.minSize.width - 2 * Self.edge
                : (visible.height - Self.bar - Self.edge) * s.width / s.height
            let anchor = NSPoint(x: r.minX, y: r.maxY) // keep the caller's left and top edges
            r = frame(screenWidth: w)
            r.origin = NSPoint(x: anchor.x, y: anchor.y - r.height)
        }
        r.origin.x = min(max(r.minX, visible.minX), visible.maxX - r.width)
        r.origin.y = min(max(r.minY, visible.minY), visible.maxY - r.height)
        window.setFrame(r, display: true, animate: true)
    }

    /// View ▸ Actual Size: the size the window opens at (85% of the screen's height).
    func defaultFrame() -> NSRect {
        let h = ((window.screen ?? NSScreen.main)?.visibleFrame.height ?? 900) * 0.85
        let s = video.videoSize
        return frame(screenWidth: (h - Self.bar - Self.edge) * s.width / s.height)
    }

    /// View ▸ Phone Size: the phone screen at its real physical size on this display.
    func showPhoneSize() {
        guard let mm = phoneWidthMM, let screen = window.screen ?? NSScreen.main,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return NSSound.beep() }
        let displayMM = CGDisplayScreenSize(id).width
        guard displayMM > 0 else { return NSSound.beep() }
        place(frame(screenWidth: mm * screen.frame.width / displayMM))
    }

    private var liveStart: (frame: NSRect, mouse: NSPoint)?
    func windowWillStartLiveResize(_ n: Notification) { liveStart = (window.frame, NSEvent.mouseLocation) }
    func windowDidEndLiveResize(_ n: Notification) { liveStart = nil }

    /// macOS's proposed size is unreliable for keeping a shape: on top-edge drags it keeps proposing the
    /// width from the start of the drag, which made the window flip between two sizes. So the size comes from
    /// how far the pointer has moved since the drag began, for the edge or corner that was grabbed.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let st = liveStart else { return frameSize }
        return Self.liveSize(start: st.frame, grabbed: st.mouse, pointer: NSEvent.mouseLocation, video: video.videoSize, minWidth: sender.minSize.width)
    }

    static func liveSize(start f: NSRect, grabbed p: NSPoint, pointer m: NSPoint, video s: CGSize, minWidth: CGFloat) -> NSSize {
        func size(width w: CGFloat) -> NSSize { NSSize(width: w, height: (w - 2 * Self.edge) * s.height / s.width + Self.bar + Self.edge) }
        func width(height h: CGFloat) -> CGFloat { (h - Self.bar - Self.edge) * s.width / s.height + 2 * Self.edge }
        let near: CGFloat = 12 // macOS's resize zones reach a little past the window's edges
        let dx = m.x - p.x, dy = m.y - p.y
        var candidates: [CGFloat] = []
        if p.x < f.minX + near { candidates.append(f.width - dx) }
        if p.x > f.maxX - near { candidates.append(f.width + dx) }
        if p.y > f.maxY - near { candidates.append(width(height: f.height + dy)) }
        if p.y < f.minY + near { candidates.append(width(height: f.height - dy)) }
        // Corners give two candidates; the larger one changes smoothly as the pointer moves (no flip-flop).
        let w = max(candidates.max() ?? f.width, minWidth)
        return size(width: w)
    }

    /// Resizes DeskReach didn't make (macOS window tiling when the window is dragged to a screen edge, Mission
    /// Control, other apps) can stretch the window off the phone's shape, leaving black bars beside the picture.
    /// Then it takes the largest phone-shaped size that fits in the space it was given, centred there.
    private func keepPhoneShape() {
        let f = window.frame, s = video.videoSize
        let widthForHeight = (f.height - Self.bar - Self.edge) * s.width / s.height + 2 * Self.edge
        guard abs(widthForHeight - f.width) > 1 else { return }
        let n = widthForHeight < f.width
            ? NSSize(width: widthForHeight, height: f.height)
            : NSSize(width: f.width, height: (f.width - 2 * Self.edge) * s.height / s.width + Self.bar + Self.edge)
        window.setFrame(NSRect(x: f.midX - n.width / 2, y: f.midY - n.height / 2, width: n.width, height: n.height), display: true)
    }

    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool { false } // double-clicking the bar

    func windowDidResize(_ n: Notification) {
        layout()
        window.invalidateShadow() // the see-through window's shadow is drawn from its visible shape
        if !window.inLiveResize { keepPhoneShape() }
    }
    // AppKit puts the window buttons back in their default place when the window gains or loses focus.
    func windowDidBecomeKey(_ n: Notification) { layout() }
    func windowDidResignKey(_ n: Notification) { layout() }

    func windowWillClose(_ n: Notification) {
        hoverTimer?.invalidate()
        shadowTimer?.invalidate()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        watch = nil
        session += 1
        conn?.close()
        conn = nil
        server?.terminate()
        onClose?()
    }
}
