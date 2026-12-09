import AppKit
import AVFoundation

/// Shows the phone screen (hardware H.264 decode via AVSampleBufferDisplayLayer) and turns
/// mouse, trackpad and keyboard input into touches and keys for the phone.
final class VideoView: NSView {
    private let display = AVSampleBufferDisplayLayer()
    private var format: CMVideoFormatDescription?
    private(set) var videoSize = CGSize(width: 1080, height: 2400)
    var send: ((Data) -> Void)?
    var onVideoSize: ((CGSize) -> Void)?
    var onFirstFrame: (() -> Void)?
    private var shownFrame = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        display.videoGravity = .resizeAspect
        display.frame = bounds
        display.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(display)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Video

    func handle(_ type: Wire.In, _ p: Data) {
        switch type {
        case .config:
            guard p.count > 4 else { return }
            let size = CGSize(width: Int(p[0]) << 8 | Int(p[1]), height: Int(p[2]) << 8 | Int(p[3]))
            format = h264Format(nalUnits(p.dropFirst(4)))
            display.sampleBufferRenderer.flush()
            if size != videoSize { videoSize = size; onVideoSize?(size) }
        case .frame, .keyframe:
            guard let format else { return }
            if display.sampleBufferRenderer.status == .failed {
                display.sampleBufferRenderer.flush()
                send?(Out.keyframe)
                return
            }
            guard let sb = sampleBuffer(avcc(nalUnits(p)), format) else { return }
            display.sampleBufferRenderer.enqueue(sb)
            if !shownFrame { shownFrame = true; onFirstFrame?() }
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
    override func mouseDown(with e: NSEvent) { let (x, y) = point(e); send?(Out.touch(.down, x, y)) }
    override func mouseDragged(with e: NSEvent) { let (x, y) = point(e); send?(Out.touch(.move, x, y)) }
    override func mouseUp(with e: NSEvent) { let (x, y) = point(e); send?(Out.touch(.up, x, y)) }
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
    @objc func paste(_ s: Any?) {
        if let t = NSPasteboard.general.string(forType: .string), !t.isEmpty { send?(Out.text(t)) }
    }
}
