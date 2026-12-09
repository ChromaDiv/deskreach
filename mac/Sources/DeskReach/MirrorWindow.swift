import AppKit
import QuartzCore
import Network

/// A phone-shaped window showing one phone. The strip at the top drags the window, so the
/// picture itself (including the phone's status bar) stays fully touchable.
final class MirrorWindowController: NSObject, NSWindowDelegate {
    static let bar: CGFloat = 28

    let device: Device
    let window: NSWindow
    private let video = VideoView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var conn: MirrorConnection?
    private var endpoint: NWEndpoint?
    private var server: Process?
    private var token: String? // set while connecting straight over Wi-Fi
    var onClose: (() -> Void)?

    init(device: Device) {
        self.device = device
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 780 + Self.bar),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = device.name
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 200, height: 300)
        window.delegate = self

        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.cgColor
        window.contentView = content
        video.frame = NSRect(x: 0, y: 0, width: 360, height: 780)
        video.autoresizingMask = [.width, .height]
        video.layer?.cornerRadius = 14
        video.layer?.masksToBounds = true
        content.addSubview(video)
        status.textColor = .secondaryLabelColor
        status.alignment = .center
        status.font = .systemFont(ofSize: 13)
        status.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(status)
        NSLayoutConstraint.activate([
            status.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -40),
        ])

        window.addTitlebarAccessoryViewController(navBar())
        video.send = { [weak self] d in self?.conn?.send(d) }
        video.onVideoSize = { [weak self] s in self?.fit(s) }
        video.onFirstFrame = { [weak self] in self?.status.isHidden = true }
        fit(video.videoSize)
        window.center()
    }

    func start() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(video)
        say("Connecting to \(device.name)…")
        let serial = device.serial, wireless = device.wireless
        DispatchQueue.global().async {
            DeviceFinder.ensureInstalled(serial)
            DeviceFinder.stopServer(serial)
            // Over Wi-Fi, video goes straight from the phone to this Mac: adb's tunnel delivers it in bursts.
            let ip = wireless ? DeviceFinder.wifiIP(serial) : nil
            DispatchQueue.main.async {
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
        let serial = device.serial
        DispatchQueue.global().async {
            DeviceFinder.stopServer(serial)
            let port = DeviceFinder.forward(serial)
            DispatchQueue.main.async {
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
        if server?.isRunning != true { server = DeviceFinder.startServer(device.serial, token: token) }
        let c = MirrorConnection(endpoint: endpoint, code: token ?? "000000")
        let rate = RateControl()
        c.onPacket = { [weak self, weak c] t, pts, p in
            self?.video.handle(t, p)
            // Keyframes are big by nature; judging the network by them would cut quality for nothing.
            if t == .frame, let q = rate.frame(ptsMicros: pts, now: CACurrentMediaTime()) {
                c?.send(Out.quality(q))
                if ProcessInfo.processInfo.environment["DR_DEBUG"] == "1" { FileHandle.standardError.write(Data("quality \(q)%\n".utf8)) }
            }
        }
        c.onEnd = { [weak self] end in
            guard let self else { return }
            if case .ended(true, _) = end {
                self.say("Reconnecting…")
                return self.attempt(deadline: Date().addingTimeInterval(15))
            }
            if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.attempt(deadline: deadline) }
            } else if self.token != nil {
                self.useTunnel()
            } else if case .ended(_, let why) = end {
                self.say("Couldn't connect: \(why)\nClose this window and try again.")
            }
        }
        conn = c
        c.start()
    }

    /// Android's buttons in the title bar, right side: shade toggle, Back ◁, Home ○, Recents □, app drawer.
    private func navBar() -> NSTitlebarAccessoryViewController {
        func button(_ symbol: String, _ label: String, _ key: Wire.Key) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: self, action: #selector(press(_:)))
            b.tag = Int(key.rawValue)
            b.isBordered = false
            b.contentTintColor = .secondaryLabelColor
            b.toolTip = label
            b.setAccessibilityLabel(label)
            b.widthAnchor.constraint(equalToConstant: 26).isActive = true
            return b
        }
        let stack = NSStackView(views: [
            button("chevron.down", "Open or close notifications", .notifications),
            button("arrowtriangle.backward", "Back", .back),
            button("circle", "Home", .home),
            button("square", "Recent apps", .recents),
            button("square.grid.3x3", "App drawer", .apps),
        ])
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 8)
        stack.frame = NSRect(x: 0, y: 0, width: 148, height: Self.bar)
        let c = NSTitlebarAccessoryViewController()
        c.view = stack
        c.layoutAttribute = .trailing
        return c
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
        let h = min(maxH * 0.85, size.height) - Self.bar
        let w = h * size.width / size.height
        var f = window.frame
        let top = f.maxY
        f.size = NSSize(width: w, height: h + Self.bar)
        f.origin.y = top - f.height
        window.setFrame(f, display: true, animate: false)
        video.frame = NSRect(x: 0, y: 0, width: w, height: h)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let s = video.videoSize
        return NSSize(width: frameSize.width, height: frameSize.width * s.height / s.width + Self.bar)
    }

    func windowWillClose(_ n: Notification) {
        conn?.close()
        conn = nil
        server?.terminate()
        onClose?()
    }
}
