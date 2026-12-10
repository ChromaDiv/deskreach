import AppKit
import CoreMedia
import Foundation

/// The DeskReach wire protocol (TCP, big-endian). Must match android/.../MirrorService.kt.
///
/// Handshake: Mac sends "DRK1" + 6-byte pairing code; phone answers "DRK1" + status (0 ok, 1 wrong code).
/// Phone → Mac packets: type u8, pts i64 (µs), length u32, payload.
///   1 config: width u16, height u16, then parameter sets (Annex-B): H.264 SPS/PPS or HEVC VPS/SPS/PPS
///   2 frame, 3 keyframe: one access unit (Annex-B)
/// Mac → phone: see `Out`. 6 quality: percent of the phone's full bitrate, from `RateControl`.
enum Wire {
    static let port: UInt16 = 27183
    static let magic = Array("DRK1".utf8)
    enum In: UInt8 { case config = 1, frame = 2, keyframe = 3 }
    enum Touch: UInt8 { case down = 0, up = 1, move = 2 }
    enum Key: UInt8 { case back = 1, home = 2, recents = 3, notifications = 4, lock = 5, apps = 7, screenOff = 8, screenOn = 9, backspace = 10, enter = 11 }
}

/// Control packets, Mac → phone. Coordinates are 0…1 of the phone screen.
enum Out {
    static func touch(_ a: Wire.Touch, _ x: Float, _ y: Float) -> Data {
        var d = Data([1, a.rawValue]); d.f32(x); d.f32(y); return d
    }
    static func key(_ k: Wire.Key) -> Data { Data([2, k.rawValue]) }
    static func text(_ s: String) -> Data {
        let u = Data(String(s.prefix(1000)).utf8)
        var d = Data([3]); d.u16(UInt16(u.count)); d.append(u); return d
    }
    static func scroll(_ x: Float, _ y: Float, _ dx: Float, _ dy: Float) -> Data {
        var d = Data([4]); d.f32(x); d.f32(y); d.f32(dx); d.f32(dy); return d
    }
    static let keyframe = Data([5])
    static func quality(_ percent: Int) -> Data { Data([6, UInt8(min(max(percent, 10), 100))]) }
}

extension Data {
    mutating func f32(_ v: Float) { Swift.withUnsafeBytes(of: v.bitPattern.bigEndian) { append(contentsOf: $0) } }
    mutating func u16(_ v: UInt16) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }
}

/// Splits an Annex-B stream (00 00 01 or 00 00 00 01 start codes) into NAL units.
func nalUnits(_ d: Data) -> [Data] {
    let b = [UInt8](d)
    var starts: [(code: Int, body: Int)] = []
    var i = 0
    while i + 2 < b.count {
        if b[i] == 0, b[i + 1] == 0, b[i + 2] == 1 {
            starts.append((i > 0 && b[i - 1] == 0 ? i - 1 : i, i + 3))
            i += 3
        } else {
            i += 1
        }
    }
    return starts.indices.map { k in
        Data(b[starts[k].body ..< (k + 1 < starts.count ? starts[k + 1].code : b.count)])
    }
}

/// HEVC parameter sets start with a VPS (NAL type 32); H.264 ones with an SPS (type 7).
func isHEVC(_ nals: [Data]) -> Bool { nals.first.map { !$0.isEmpty && ($0[$0.startIndex] >> 1) & 0x3F == 32 } ?? false }

private func nalType(_ n: Data, hevc: Bool) -> UInt8 { hevc ? (n[n.startIndex] >> 1) & 0x3F : n[n.startIndex] & 0x1F }

/// NAL units → length-prefixed (4 bytes) form, as VideoToolbox wants. Drops parameter sets and access unit delimiters.
func avcc(_ nals: [Data], hevc: Bool = false) -> Data {
    let skip: Set<UInt8> = hevc ? [32, 33, 34, 35] : [7, 8, 9]
    var out = Data()
    for n in nals where !n.isEmpty && !skip.contains(nalType(n, hevc: hevc)) {
        withUnsafeBytes(of: UInt32(n.count).bigEndian) { out.append(contentsOf: $0) }
        out.append(n)
    }
    return out
}

/// The format description for a config packet's parameter sets (H.264 SPS+PPS, or HEVC VPS+SPS+PPS).
func videoFormat(_ nals: [Data]) -> CMVideoFormatDescription? {
    let hevc = isHEVC(nals)
    let wanted: [UInt8] = hevc ? [32, 33, 34] : [7, 8]
    let sets = wanted.compactMap { t in nals.first { !$0.isEmpty && nalType($0, hevc: hevc) == t }.map { [UInt8]($0) } }
    guard sets.count == wanted.count else { return nil }
    var fmt: CMVideoFormatDescription?
    // Pointers stay valid only inside the closures, so build them by nesting.
    func with(_ i: Int, _ ptrs: [UnsafePointer<UInt8>]) {
        if i == sets.count {
            let sizes = sets.map(\.count)
            if hevc {
                _ = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                    allocator: nil, parameterSetCount: sets.count, parameterSetPointers: ptrs, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &fmt)
            } else {
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: sets.count, parameterSetPointers: ptrs, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, formatDescriptionOut: &fmt)
            }
            return
        }
        sets[i].withUnsafeBufferPointer { with(i + 1, ptrs + [$0.baseAddress!]) }
    }
    with(0, [])
    return fmt
}

/// One access unit (length-prefixed) → a sample buffer for VideoToolbox.
func sampleBuffer(_ data: Data, _ format: CMVideoFormatDescription) -> CMSampleBuffer? {
    var block: CMBlockBuffer?
    let n = data.count
    guard n > 0, CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: n, blockAllocator: nil, customBlockSource: nil,
        offsetToData: 0, dataLength: n, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
        let block else { return nil }
    data.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: n) }
    var sb: CMSampleBuffer?
    var size = n
    CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
                              sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
                              sampleSizeArray: &size, sampleBufferOut: &sb)
    return sb
}

/// Adapts the phone's bitrate to the network. A frame's lateness is (arrival − capture time) minus the
/// smallest such value lately (which absorbs the clock offset between phone and Mac).
///
/// Only a *standing* delay means the network is overloaded: then even the least-late frame in a window is
/// late, because a queue has built up. Single late frames are Wi-Fi power-save hiccups that a lower bitrate
/// can't fix (measured on a Pixel 8: ~7% of frames 70–105 ms late, at any frame size), so they're ignored.
/// Overloaded: cut the bitrate 30% at once. Two calm seconds: raise it 10%. Network queue only.
final class RateControl {
    private(set) var percent = 100
    private var minNow = Double.infinity, minPrev = Double.infinity, bucketStart = 0.0 // 5 s buckets
    private var windowStart = 0.0, leastLate = Double.infinity, calmSince = 0.0

    /// Feed every non-key frame; returns a new percent when it should change.
    func frame(ptsMicros: Int64, now: Double) -> Int? {
        let offset = now * 1000 - Double(ptsMicros) / 1000 // ms
        if now - bucketStart > 5 { minPrev = minNow; minNow = .infinity; bucketStart = now }
        minNow = min(minNow, offset)
        if windowStart == 0 { windowStart = now; calmSince = now }
        leastLate = min(leastLate, offset - min(minNow, minPrev))
        guard now - windowStart >= 0.3 else { return nil } // judge every 300 ms
        defer { windowStart = now; leastLate = .infinity }
        let old = percent
        if leastLate > 40 {
            percent = max(20, percent * 7 / 10)
            calmSince = now
        } else if leastLate > 15 {
            calmSince = now // not calm: hold
        } else if now - calmSince >= 2, percent < 100 {
            percent = min(100, percent + 10)
            calmSince = now
        }
        return percent != old ? percent : nil
    }
}

/// `DeskReach --selftest`: checks the parsing and encoding above.
func selfTest() {
    let stream = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 9, 9, 9])
    let nals = nalUnits(stream)
    precondition(nals.map { [UInt8]($0) } == [[0x67, 1, 2], [0x68, 3], [0x65, 9, 9, 9]], "nalUnits")
    precondition([UInt8](avcc(nals)) == [0, 0, 0, 4, 0x65, 9, 9, 9], "avcc")
    // Real 320x240 parameter sets (made with ffmpeg h264_videotoolbox / hevc_videotoolbox).
    precondition(videoFormat(nalUnits(Data([0, 0, 0, 1, 0x27, 0x64, 0x00, 0x0D, 0xAC, 0x56, 0x81, 0x41, 0xF9,
                                           0, 0, 0, 1, 0x28, 0xEE, 0x3C, 0xB0]))) != nil, "H.264 format")
    let hevcSets = nalUnits(Data([0x00, 0x00, 0x00, 0x01, 0x40, 0x01, 0x0C, 0x01, 0xFF, 0xFF, 0x01, 0x60, 0x00, 0x00, 0x03, 0x00, 0xB0, 0x00, 0x00, 0x03, 0x00, 0x00, 0x03, 0x00, 0x3C, 0x17, 0x02, 0x40,
        0x00, 0x00, 0x00, 0x01, 0x42, 0x01, 0x01, 0x01, 0x60, 0x00, 0x00, 0x03, 0x00, 0xB0, 0x00, 0x00, 0x03, 0x00, 0x00, 0x03, 0x00, 0x3C, 0xA0, 0x0A, 0x08, 0x0F, 0x16, 0x20, 0x5E, 0xE4, 0x59, 0x14, 0xBF, 0xF2, 0xE7, 0xF1, 0x3F, 0xAC, 0x05, 0xA8, 0x10, 0x10, 0x10, 0x04,
        0x00, 0x00, 0x00, 0x01, 0x44, 0x01, 0xC0, 0x72, 0xF0, 0x53, 0x24]))
    precondition(isHEVC(hevcSets) && videoFormat(hevcSets) != nil, "HEVC format")
    precondition([UInt8](avcc([Data([0x40, 1]), Data([0x26, 1, 7])], hevc: true)) == [0, 0, 0, 3, 0x26, 1, 7], "HEVC avcc")
    precondition([UInt8](Out.touch(.down, 0.5, 1)) == [1, 0, 0x3F, 0, 0, 0, 0x3F, 0x80, 0, 0], "touch")
    precondition([UInt8](Out.text("hé")) == [3, 0, 3, 0x68, 0xC3, 0xA9], "text")
    // RateControl: hiccups (every 10th frame 100 ms late) keep 100%; a standing 150 ms delay cuts it;
    // calm seconds bring it back.
    let rc = RateControl()
    var t = 100.0, pts: Int64 = 0, n = 0
    func feed(_ seconds: Double, late: Double, hiccups: Bool = false) -> [Int] {
        var changes: [Int] = []
        let end = t + seconds
        while t < end {
            t += 1 / 60; pts += 16_667; n += 1
            let l = hiccups && n % 10 == 0 ? 0.1 : late
            if let p = rc.frame(ptsMicros: pts - Int64(l * 1_000_000), now: t + 0.5) { changes.append(p) }
        }
        return changes
    }
    precondition(feed(3, late: 0).isEmpty, "calm stays at 100")
    precondition(feed(5, late: 0, hiccups: true).isEmpty, "hiccups don't cut quality")
    precondition(feed(0.7, late: 0.15).first == 70, "standing delay cuts to 70")
    _ = feed(30, late: 0)
    precondition(rc.percent == 100, "recovers to 100 when calm")
    // Resize handles follow the rounded corner: on the curve yes, out at the square corner point no.
    let edges = ResizeEdges()
    edges.active = { true }
    edges.screen = { NSRect(x: 0, y: 0, width: 300, height: 600) }
    edges.radius = { 40 }
    precondition(edges.edge(at: NSPoint(x: 10, y: 10)) == .bottomLeft, "handle on the rounded corner")
    precondition(edges.edge(at: NSPoint(x: -5, y: -5)) == nil, "no handle out at the square corner point")
    precondition(edges.edge(at: NSPoint(x: -3, y: 300)) == .left && edges.edge(at: NSPoint(x: 302, y: 300)) == .right, "side handles")
    precondition(edges.edge(at: NSPoint(x: 150, y: -4)) == .bottom, "bottom handle")
    precondition(edges.edge(at: NSPoint(x: 150, y: 300)) == nil && edges.edge(at: NSPoint(x: -3, y: 590)) == nil, "none inside or along the top")
    // Corner resize: a wobbly diagonal drag outward only ever grows the window (it used to jump back and forth).
    var last: CGFloat = 0
    for i in 0..<200 {
        let t = CGFloat(i), wobble = CGFloat(i % 2 == 0 ? 0.6 : -0.6)
        let f = MirrorWindowController.resized(.bottomRight, from: NSRect(x: 100, y: 100, width: 400, height: 900),
                                               moved: CGPoint(x: t + wobble, y: -(t - wobble)), video: CGSize(width: 1080, height: 2400), minWidth: 220)
        precondition(f.width >= last - 1.3, "corner resize jumped back at step \(i)")
        precondition(abs(f.maxY - 1000) < 0.001, "top edge stays put")
        last = f.width
    }
    // Live resize from the top edge and the top-left corner: the size follows the pointer steadily, never flipping.
    let start = NSRect(x: 100, y: 100, width: 400, height: 900)
    for grab in [NSPoint(x: 300, y: 1000), NSPoint(x: 100, y: 1000)] {
        var lastW: CGFloat = 0
        for i in 0..<150 {
            let t = CGFloat(i), j = CGFloat(i % 2 == 0 ? 0.6 : -0.6)
            let n = MirrorWindowController.liveSize(start: start, grabbed: grab, pointer: NSPoint(x: grab.x - t + j, y: grab.y + t - j),
                                                    video: CGSize(width: 1080, height: 2400), minWidth: 270)
            precondition(n.width >= lastW - 1.3, "live resize flipped at step \(i)")
            lastW = n.width
        }
    }
    print("selftest ok")
}
