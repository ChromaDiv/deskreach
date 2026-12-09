import AppKit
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
    private var launchedApp = false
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
        switch device.kind {
        case .wifi(let ep):
            endpoint = ep
            attempt(code: UserDefaults.standard.string(forKey: codeKey), deadline: Date())
        case .usb(let serial):
            DispatchQueue.global().async {
                let port = DeviceFinder.forward(serial)
                DispatchQueue.main.async {
                    guard let port else { return self.say("Couldn't reach the phone over the cable. Unplug it, plug it back in and allow USB debugging.") }
                    self.endpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
                    self.attempt(code: "000000", deadline: .distantFuture) // wait while the phone owner starts sharing
                }
            }
        }
    }

    private var codeKey: String { "code." + device.id }

    /// Connects; over the cable it keeps retrying while the phone owner taps "Start now".
    private func attempt(code: String?, deadline: Date, wrongCode: Bool = false) {
        guard window.isVisible, let endpoint else { return }
        guard let code = code ?? askCode(wrong: wrongCode) else { return say("Not paired. Close this window to go back.") }
        let c = MirrorConnection(endpoint: endpoint, code: code)
        c.onPacket = { [weak self] t, p in self?.video.handle(t, p) }
        c.onEnd = { [weak self] end in
            guard let self else { return }
            switch end {
            case .badCode:
                UserDefaults.standard.removeObject(forKey: self.codeKey)
                self.attempt(code: nil, deadline: deadline, wrongCode: true)
            case .ended(let started, let why):
                if started {
                    self.status.isHidden = false
                    self.say("Reconnecting…")
                    self.attempt(code: code, deadline: Date().addingTimeInterval(20))
                } else if Date() < deadline {
                    if case .usb(let serial) = self.device.kind, !self.launchedApp {
                        self.launchedApp = true
                        self.say("On your phone, tap Start sharing, then Start now.")
                        DispatchQueue.global().async { DeviceFinder.launchApp(serial) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.attempt(code: code, deadline: deadline) }
                } else {
                    self.say("Couldn't connect: \(why)\nMake sure DeskReach is sharing on the phone, then close this window and try again.")
                }
            }
        }
        conn = c
        c.start()
        if !device.isUSB { UserDefaults.standard.set(code, forKey: codeKey) } // cleared again if the phone rejects it
    }

    private func askCode(wrong: Bool) -> String? {
        let a = NSAlert()
        a.messageText = wrong ? "That code didn't match" : "Pair with \(device.name)"
        a.informativeText = "Enter the 6-digit code shown in DeskReach on your phone."
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        f.placeholderString = "6-digit code"
        a.accessoryView = f
        a.addButton(withTitle: "Pair")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let code = f.stringValue.filter(\.isNumber)
        return code.count == 6 ? code : askCode(wrong: true)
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
        onClose?()
    }
}
