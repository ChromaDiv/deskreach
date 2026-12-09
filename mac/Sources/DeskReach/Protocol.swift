import CoreMedia
import Foundation

/// The DeskReach wire protocol (TCP, big-endian). Must match android/.../MirrorService.kt.
///
/// Handshake: Mac sends "DRK1" + 6-byte pairing code; phone answers "DRK1" + status (0 ok, 1 wrong code).
/// Phone → Mac packets: type u8, pts i64 (µs), length u32, payload.
///   1 config: width u16, height u16, then H.264 SPS/PPS (Annex-B)
///   2 frame, 3 keyframe: one H.264 access unit (Annex-B)
/// Mac → phone: see `Out`.
enum Wire {
    static let port: UInt16 = 27183
    static let magic = Array("DRK1".utf8)
    enum In: UInt8 { case config = 1, frame = 2, keyframe = 3 }
    enum Touch: UInt8 { case down = 0, up = 1, move = 2 }
    enum Key: UInt8 { case back = 1, home = 2, recents = 3, notifications = 4, lock = 5, backspace = 10, enter = 11 }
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

/// NAL units → AVCC (4-byte length prefixes), as VideoToolbox wants. Drops SPS, PPS and AUD.
func avcc(_ nals: [Data]) -> Data {
    var out = Data()
    for n in nals where !n.isEmpty && ![7, 8, 9].contains(n[n.startIndex] & 0x1F) {
        withUnsafeBytes(of: UInt32(n.count).bigEndian) { out.append(contentsOf: $0) }
        out.append(n)
    }
    return out
}

func h264Format(_ nals: [Data]) -> CMVideoFormatDescription? {
    guard let sps = nals.first(where: { !$0.isEmpty && $0[$0.startIndex] & 0x1F == 7 }),
          let pps = nals.first(where: { !$0.isEmpty && $0[$0.startIndex] & 0x1F == 8 }) else { return nil }
    let s = [UInt8](sps), p = [UInt8](pps)
    var fmt: CMVideoFormatDescription?
    s.withUnsafeBufferPointer { sp in
        p.withUnsafeBufferPointer { pp in
            let ptrs = [sp.baseAddress!, pp.baseAddress!]
            _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: nil, parameterSetCount: 2, parameterSetPointers: ptrs,
                parameterSetSizes: [s.count, p.count], nalUnitHeaderLength: 4, formatDescriptionOut: &fmt)
        }
    }
    return fmt
}

/// One AVCC access unit → a sample buffer marked "show now" (no clock, no buffering).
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
    if let sb, let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) {
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(atts, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sb
}

/// `DeskReach --selftest`: checks the parsing and encoding above.
func selfTest() {
    let stream = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 9, 9, 9])
    let nals = nalUnits(stream)
    precondition(nals.map { [UInt8]($0) } == [[0x67, 1, 2], [0x68, 3], [0x65, 9, 9, 9]], "nalUnits")
    precondition([UInt8](avcc(nals)) == [0, 0, 0, 4, 0x65, 9, 9, 9], "avcc")
    // A real 320x240 SPS/PPS (made with ffmpeg h264_videotoolbox).
    precondition(h264Format(nalUnits(Data([0, 0, 0, 1, 0x27, 0x64, 0x00, 0x0D, 0xAC, 0x56, 0x81, 0x41, 0xF9,
                                           0, 0, 0, 1, 0x28, 0xEE, 0x3C, 0xB0]))) != nil, "h264Format")
    precondition([UInt8](Out.touch(.down, 0.5, 1)) == [1, 0, 0x3F, 0, 0, 0, 0x3F, 0x80, 0, 0], "touch")
    precondition([UInt8](Out.text("hé")) == [3, 0, 3, 0x68, 0xC3, 0xA9], "text")
    print("selftest ok")
}
