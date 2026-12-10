import AppKit
import QuartzCore
import Network
import Combine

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
    private let frame = NSVisualEffectView() // the glass: a blur of what is behind the window
    private let tint = NSView()               // darkens the glass and draws its rim
    private let frameShape = CAShapeLayer()
    private let buttons = NSStackView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var conn: MirrorConnection?
    private var endpoint: NWEndpoint?
    private var server: Process?
    private var token: String? // set while connecting straight over Wi-Fi
    private var hoverTimer: Timer?
    private var shadowTimer: Timer?
    private var monitors: [Any] = []
    private var lastHover = Date()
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
        window.minSize = NSSize(width: 220, height: 420)
        window.delegate = self

        let content = NSView()
        window.contentView = content
        // Dark glass like iPhone Mirroring's frame: blurred background, tinted dark enough that a colourful
        // wallpaper only shows faintly, with a soft light rim.
        frame.material = .hudWindow
        frame.blendingMode = .behindWindow
        frame.state = .active
        frame.appearance = NSAppearance(named: .darkAqua)
        content.addSubview(frame)
        tint.wantsLayer = true
        frameShape.fillColor = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.1, alpha: 0.62).cgColor
        frameShape.strokeColor = NSColor(white: 1, alpha: 0.16).cgColor
        frameShape.lineWidth = 1
        tint.layer?.addSublayer(frameShape)
        content.addSubview(tint)
        video.layer?.masksToBounds = true
        content.addSubview(video)

        buttons.spacing = 8 // iPhone Mirroring spaces its bar buttons widely
        for (symbol, label, key) in [("chevron.down", "Open or close notifications", Wire.Key.notifications),
                                     ("arrowtriangle.backward", "Back", .back), ("circle", "Home", .home),
                                     ("square", "Recent apps", .recents), ("square.grid.3x3", "App drawer", .apps)] {
            let b = BarButton(symbol: symbol, label: label, target: self, action: #selector(press(_:)))
            b.tag = Int(key.rawValue)
            buttons.addArrangedSubview(b)
        }
        content.addSubview(buttons)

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
        video.onVideoSize = { [weak self] s in self?.fit(s) }
        video.onFirstFrame = { [weak self] in self?.status.isHidden = true; self?.showingVideo = true }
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
        let b = window.contentView!.bounds, e = Self.edge
        frame.frame = b
        tint.frame = b
        video.frame = NSRect(x: e, y: e, width: b.width - 2 * e, height: b.height - e - Self.bar)
        let radius = video.frame.width * 0.13 // phone-like screen corners
        video.layer?.cornerRadius = radius
        // Bottom corners concentric with the screen; top corners softer, so the window buttons sit inside them.
        let shape = roundedRect(b.insetBy(dx: 0.5, dy: 0.5), top: 26, bottom: radius + e)
        frameShape.path = shape
        frame.maskImage = NSImage(size: b.size, flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(cgPath: shape).fill()
            return true
        }
        // Traffic lights moved in from the rounded corner (AppKit puts them at x = 7, 27, 47).
        for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let button = window.standardWindowButton(kind) else { continue }
            // Centred 20 pt below the top, as on iPhone Mirroring's bar.
            button.setFrameOrigin(NSPoint(x: 18 + CGFloat(i) * 20, y: (button.superview?.bounds.height ?? 28) - 20 - button.frame.height / 2))
        }
        let size = buttons.fittingSize
        // Centred on the traffic lights, 20 pt below the top.
        buttons.frame = NSRect(x: b.width - size.width - 12, y: b.height - 20 - size.height / 2, width: size.width, height: size.height)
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

    /// Shows the frame and bar while the pointer is on the top bar (or the top edge of the screen just below
    /// it), and while dragging; fades them out 0.5 s after it leaves. Pointer moves are watched as they happen
    /// (in this app and others), so the bar answers at once; a light timer handles the delayed hide.
    private func checkHover() {
        guard window.isVisible else { return }
        let f = window.frame, p = NSEvent.mouseLocation
        let zone = NSRect(x: f.minX, y: f.maxY - Self.bar - 16, width: f.width, height: Self.bar + 16)
        if zone.contains(p) || (chromeShown && NSEvent.pressedMouseButtons != 0 && f.contains(p)) || !showingVideo { // keep it up while connecting
            lastHover = Date()
        }
        setChrome(Date().timeIntervalSince(lastHover) < 0.5)
    }

    private func setChrome(_ show: Bool) {
        guard show != chromeShown else { return }
        chromeShown = show
        let views: [NSView] = [frame, tint, buttons] + [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        if show { views.forEach { $0.isHidden = false }; layout() } // AppKit may have moved the window buttons back
        // Quick to appear, gentler to leave, both eased.
        let duration = show ? 0.16 : 0.3
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: show ? .easeOut : .easeInEaseOut)
            views.forEach { $0.animator().alphaValue = show ? 1 : 0 }
        }, completionHandler: { [weak self] in
            guard let self, self.chromeShown == show else { return }
            if !show { views.forEach { $0.isHidden = true } } // hidden buttons can't be clicked by accident
        })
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
        c.onPacket = { [weak self, weak c] t, pts, p in
            self?.video.handle(t, p)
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

    @objc private func press(_ b: NSButton) {
        guard let k = Wire.Key(rawValue: UInt8(b.tag)) else { return }
        conn?.send(Out.key(k))
        window.makeFirstResponder(video) // keep typing going to the phone
    }

    private func say(_ s: String) {
        status.stringValue = s
        status.isHidden = false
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

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let s = video.videoSize
        return NSSize(width: frameSize.width, height: (frameSize.width - 2 * Self.edge) * s.height / s.width + Self.bar + Self.edge)
    }

    func windowDidResize(_ n: Notification) { layout() }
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
