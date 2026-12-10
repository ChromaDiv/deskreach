// glyph-only <full.png> <backing.png> <out.png>
// Keeps only what Apple's renderer drew on top of its backing: pixels where the full render differs from the
// backing-only render (the glass artwork, its glow and shadow), with a soft edge; everything else becomes
// transparent. Used for the Clear styles, where the app supplies real see-through glass instead of the backing.
import AppKit

func pixels(_ path: String) -> (data: [UInt8], w: Int, h: Int) {
    let img = NSImage(contentsOfFile: path)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let w = img.width, h = img.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (data, w, h)
}

let a = CommandLine.arguments
let full = pixels(a[1]), base = pixels(a[2])
var out = [UInt8](repeating: 0, count: full.data.count)
for i in stride(from: 0, to: full.data.count, by: 4) {
    var diff = 0
    for c in 0..<4 { diff = max(diff, abs(Int(full.data[i + c]) - Int(base.data[i + c]))) }
    let keep = min(1.0, Double(diff) / 28.0) // soft: faint differences (glow, shadow) come through partly
    for c in 0..<4 { out[i + c] = UInt8(Double(full.data[i + c]) * keep) } // premultiplied, so scale all four
}
let ctx = CGContext(data: &out, width: full.w, height: full.h, bitsPerComponent: 8, bytesPerRow: full.w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[3]))
