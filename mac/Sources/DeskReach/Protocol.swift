import CoreMedia
import Foundation

/// The DeskReach wire protocol (TCP, big-endian). Must match android/.../MirrorService.kt.
///
/// Handshake: Mac sends "DRK1" + 6-byte pairing code; phone answers "DRK1" + status (0 ok, 1 wrong code).
/// Phone → Mac packets: type u8, pts i64 (µs), length u32, payload.
///   1 config: width u16, height u16, then parameter sets (Annex-B): H.264 SPS/PPS or HEVC VPS/SPS/PPS
///   2 frame, 3 keyframe: one access unit (Annex-B)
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
    print("selftest ok")
}
