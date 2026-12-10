import AppKit
import AVFoundation
import os

/// Shows the phone screen and turns mouse, trackpad and keyboard input into touches and keys for the phone.
///
/// Video path, built for the least delay: packets are decoded in hardware on the network queue as they
/// arrive, and the newest decoded frame goes straight into a layer. If frames arrive in a burst, only the
/// newest is shown; older ones are never queued for display.
final class VideoView: NSView {
    private let screen = CALayer()
    private let decoder = Decoder()
    // Network queue only:
    private var format: CMVideoFormatDescription?
    private var hevc = false
    private var waitingForKeyframe = false
    private static let debug = ProcessInfo.processInfo.environment["DR_DEBUG"] == "1"
    private var decodeTime = 0.0, decoded = 0
    // Handed from the network queue to the main thread:
    private let lock = OSAllocatedUnfairLock()
    private var latest: CVPixelBuffer?
    private var drawPending = false
    // Main thread only:
    private(set) var videoSize = CGSize(width: 1080, height: 2400)
    private var shown: CVPixelBuffer? // kept alive while on screen, so its buffer isn't reused mid-display
    var send: ((Data) -> Void)?
    var onVideoSize: ((CGSize) -> Void)?
    var onFirstFrame: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        screen.contentsGravity = .resizeAspect
        screen.frame = bounds
        // No implicit animation: otherwise the picture slides and stretches a quarter-second behind the
        // window while it's being resized. The frame follows the view in layout() instead.
        screen.actions = ["bounds": NSNull(), "position": NSNull(), "frame": NSNull(), "contents": NSNull()]
        layer?.addSublayer(screen)
        decoder.onFrame = { [weak self] in self?.present($0) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        screen.frame = bounds // follow every size change at once (no implicit animation: see init)
    }

    // MARK: Video

    /// Called on the connection's network queue.
    func handle(_ type: Wire.In, _ p: Data) {
        switch type {
        case .config:
            guard p.count > 4 else { return }
            let size = CGSize(width: Int(p[0]) << 8 | Int(p[1]), height: Int(p[2]) << 8 | Int(p[3]))
            let nals = nalUnits(p.dropFirst(4))
            hevc = isHEVC(nals)
            format = videoFormat(nals)
            if let format { decoder.configure(format) }
            waitingForKeyframe = false
            DispatchQueue.main.async {
                if size != self.videoSize { self.videoSize = size; self.onVideoSize?(size) }
            }
        case .frame, .keyframe:
            guard let format else { return }
            if waitingForKeyframe && type != .keyframe { return }
            waitingForKeyframe = false
            guard let sb = sampleBuffer(avcc(nalUnits(p), hevc: hevc), format) else { return }
            let t0 = CACurrentMediaTime()
            let ok = decoder.decode(sb)
            if Self.debug { // DR_DEBUG=1: average decode time, printed every 120 frames
                decodeTime += CACurrentMediaTime() - t0; decoded += 1
                if decoded == 120 { FileHandle.standardError.write(Data("decode \(hevc ? "HEVC" : "H.264") \(Int(decodeTime / 120 * 1000 * 10) / 10) ms\n".utf8)); decodeTime = 0; decoded = 0 }
            }
            if !ok { // e.g. the Mac slept: start over from a keyframe
                decoder.configure(format)
                waitingForKeyframe = true
                send?(Out.keyframe)
            }
        }
    }

    /// Called on the network queue for every decoded frame.
    private func present(_ frame: CVPixelBuffer) {
        let schedule = lock.withLock {
            latest = frame
            defer { drawPending = true }
            return !drawPending
        }
        guard schedule else { return } // a draw is already on its way; it will pick up this newer frame
        DispatchQueue.main.async {
            guard let frame = self.lock.withLock({ () -> CVPixelBuffer? in
                defer { self.latest = nil; self.drawPending = false }
                return self.latest
            }), let surface = CVPixelBufferGetIOSurface(frame)?.takeUnretainedValue() else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.screen.contents = surface
            CATransaction.commit()
            if self.shown == nil { self.onFirstFrame?() }
            self.shown = frame
        }
    }

    // MARK: Pointer

    /// Where the phone picture sits inside the view (letterboxed while the window resizes).
    private var picture: CGRect { AVMakeRect(aspectRatio: videoSize, insideRect: bounds) }

    private func point(_ e: NSEvent) -> (Float, Float) {
        let p = convert(e.locationInWindow, from: nil), r = picture
        let x = (p.x - r.minX) / r.width, y = 1 - (p.y - r.minY) / r.height
        return (Float(min(max(x, 0), 1)), Float(min(max(y, 0), 1)))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false } // drags on the screen are swipes, not window moves
    override func mouseDown(with e: NSEvent) { let (x, y) = point(e); logInput("down"); send?(Out.touch(.down, x, y)) }
    override func mouseDragged(with e: NSEvent) { let (x, y) = point(e); logInput("move"); send?(Out.touch(.move, x, y)) }
    override func mouseUp(with e: NSEvent) { let (x, y) = point(e); logInput("up"); send?(Out.touch(.up, x, y)) }

    private func logInput(_ what: String) {
        guard DeviceFinder.debugInput else { return }
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DeskReach")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let line = Data("\(what) \(Int(ProcessInfo.processInfo.systemUptime * 1000))\n".utf8)
        let f = dir.appendingPathComponent("input.log")
        if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: f) }
    }
    override func rightMouseDown(with e: NSEvent) { send?(Out.key(.back)) }

    override func scrollWheel(with e: NSEvent) {
        // Momentum events are sent too: the finger keeps gliding as the Mac's scroll does, so pages
        // coast to a stop instead of halting when the fingers leave the trackpad.
        let r = picture, (x, y) = point(e)
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 40 // a mouse wheel reports lines, not points
        send?(Out.scroll(x, y, Float(e.scrollingDeltaX * k / r.width), Float(e.scrollingDeltaY * k / r.height)))
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.intersection([.command, .control]).isEmpty == false { return super.keyDown(with: e) }
        switch e.keyCode {
        case 51: send?(Out.key(.backspace))
        case 36, 76: send?(Out.key(.enter))
        case 53: send?(Out.key(.back)) // Esc
        default:
            if let s = e.characters, !s.isEmpty, s.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 }) {
                send?(Out.text(s))
            }
        }
    }

    // Menu commands (Phone menu, Edit ▸ Paste) reach here through the responder chain.
    @objc func goHome(_ s: Any?) { send?(Out.key(.home)) }
    @objc func goBack(_ s: Any?) { send?(Out.key(.back)) }
    @objc func showRecents(_ s: Any?) { send?(Out.key(.recents)) }
    @objc func showNotifications(_ s: Any?) { send?(Out.key(.notifications)) }
    @objc func lockPhone(_ s: Any?) { send?(Out.key(.lock)) }
    @objc func showApps(_ s: Any?) { send?(Out.key(.apps)) }
    var onTogglePhoneScreen: (() -> Void)?
    var onZoom: ((Int) -> Void)? // +1 bigger, -1 smaller
    @objc func zoomIn(_ s: Any?) { onZoom?(1) }
    @objc func zoomOut(_ s: Any?) { onZoom?(-1) }
    var onPhoneSize: (() -> Void)?
    var onActualSize: (() -> Void)?
    @objc func phoneSize(_ s: Any?) { onPhoneSize?() }
    @objc func actualSize(_ s: Any?) { onActualSize?() }
    @objc func togglePhoneScreen(_ s: Any?) { onTogglePhoneScreen?() }
    @objc func paste(_ s: Any?) {
        if let t = NSPasteboard.general.string(forType: .string), !t.isEmpty { send?(Out.text(t)) }
    }
}
