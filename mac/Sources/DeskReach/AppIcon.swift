import AppKit

/// DeskReach's Dock icon for each of macOS's Icon & widget styles (System Settings ▸ Appearance):
///  - Default, Dark, Clear Light, Clear Dark: Apple's own Liquid Glass renderings (Icons/*.png);
///  - Tinted: drawn here as see-through glass with the glyph in the chosen tint, because macOS's tinted icons
///    take their colour from the wallpaper, which a fixed rendering can't.
/// macOS doesn't restyle an icon an app sets while running, so DeskReach picks the right one itself.
enum AppIcon {
    /// The current style and tint, e.g. ("RegularDark", "Graphite"), ("ClearAutomatic", ""). Asked of
    /// `defaults` each time: the in-process preferences cache can keep an old value after the setting changes
    /// (that left the dark icon showing in Light). Slow-ish, so call it off the main thread.
    static func readSetting() -> (style: String, tint: String, systemDark: Bool) {
        func read(_ key: String) -> String {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            p.arguments = ["read", "-g", key]
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return "" }
            let out = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Light or dark mode, also from the setting itself: with "switch automatically" on, an app's
        // effectiveAppearance can say Dark while the Mac is in Light, which showed the dark icon in Light.
        return (read("AppleIconAppearanceTheme"), read("AppleIconAppearanceTintColor"), read("AppleInterfaceStyle") == "Dark")
    }

    private static var tintName = ""

    /// One line per icon change in ~/Library/Logs/DeskReach/icon.log, to see what macOS reports when styles change.
    static func log(_ line: String) {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DeskReach")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("icon.log")
        let entry = Data("\(ISO8601DateFormatter().string(from: Date())) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(entry); try? h.close() }
        else { try? entry.write(to: file) }
    }

    static func image(style s: String, tint: String, systemDark: Bool) -> NSImage? {
        tintName = tint
        // No setting at all is Default + Light: macOS removes the value rather than storing "RegularLight"
        // (seen in icon.log). Only the "…Automatic" styles follow the system's light or dark mode.
        if s.isEmpty { return image(style: "Regular", dark: false) }
        return image(style: s, dark: s.hasSuffix("Dark") ? true : s.hasSuffix("Light") ? false : systemDark)
    }

    static func image(style s: String, dark: Bool) -> NSImage? {
        // Default, Dark and Clear are Apple's own Liquid Glass renderings of design/DeskReach.icon (made by
        // design/make-icon-composer.sh with Icon Composer's ictool), bundled as Icons/*.png.
        if s.hasPrefix("Clear") {
            // Apple's Clear artwork (cut from the renderer's solid backing) on real see-through glass, as the
            // live Dock shows other Clear icons.
            let body = dark ? glass(body: "#000000", bodyAlpha: 0.5, sheen: 0.16, glyph: nil, glyphAlpha: 0)
                            : glass(body: "#FFFFFF", bodyAlpha: 0.6, sheen: 0.35, glyph: nil, glyphAlpha: 0)
            return layered(body, rendered(dark ? "ClearDark-glyph" : "ClearLight-glyph"))
        }
        if s.hasPrefix("Tinted") {
            let tint = tintHex(tintName)
            return dark
                ? glass(body: "#000000", bodyAlpha: 0.3, sheen: 0.16, glyph: mix(tint, "#FFFFFF", 0.62), glyphAlpha: 0.85)
                : glass(body: mix(tint, "#FFFFFF", 0.85), bodyAlpha: 0.88, sheen: 0.35, glyph: mix(tint, "#000000", 0.45), glyphAlpha: 0.92)
        }
        return rendered(dark ? "Dark" : "Default")
    }

    /// `top` drawn over `bottom`, both filling a 1024 canvas.
    private static func layered(_ bottom: NSImage?, _ top: NSImage?) -> NSImage? {
        guard let bottom, let top else { return bottom ?? top }
        return NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { r in
            bottom.draw(in: r)
            top.draw(in: r)
            return true
        }
    }

    private static func rendered(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Icons").flatMap(NSImage.init(contentsOf:))
    }

    private static func rr(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> String {
        "M\(x + r) \(y) h\(w - 2 * r) a\(r) \(r) 0 0 1 \(r) \(r) v\(h - 2 * r) a\(r) \(r) 0 0 1 \(-r) \(r) h\(-(w - 2 * r)) a\(r) \(r) 0 0 1 \(-r) \(-r) v\(-(h - 2 * r)) a\(r) \(r) 0 0 1 \(r) \(-r) z"
    }

    /// The glass icon: body, sheen and rim; the display and phone as frames (rings) with see-through screens,
    /// so whatever is behind the icon shows through everywhere, as on macOS's own icons.
    private static func glass(body: String, bodyAlpha: Double, sheen: Double, glyph: String?, glyphAlpha a: Double) -> NSImage? {
        let g = glyph ?? "#000000"
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
          <defs>
            <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stop-color="#FFFFFF" stop-opacity="\(sheen)"/>
              <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/>
            </linearGradient>
            <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.6"/>
              <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0.08"/>
              <stop offset="1" stop-color="#FFFFFF" stop-opacity="0.22"/>
            </linearGradient>
            <linearGradient id="shade" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0.55" stop-color="#000000" stop-opacity="0"/>
              <stop offset="1" stop-color="#000000" stop-opacity="0.18"/>
            </linearGradient>
            <filter id="soft" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="20"/></filter>
          </defs>
          <rect x="100" y="100" width="824" height="824" rx="186" fill="\(body)" fill-opacity="\(bodyAlpha)"/>
          <rect x="100" y="100" width="824" height="824" rx="186" fill="url(#sheen)"/>
          <rect x="100" y="100" width="824" height="824" rx="186" fill="url(#shade)"/>
          <rect x="101.5" y="101.5" width="821" height="821" rx="184.5" fill="none" stroke="url(#rim)" stroke-width="3"/>
          <g filter="url(#soft)" opacity="\(glyph == nil ? 0 : bodyAlpha < 0.5 && body == "#FFFFFF" || glyphIsDark(g) ? 0.1 : 0.35)">
            <rect x="214" y="288" width="556" height="372" rx="40" fill="#000000"/>
            <rect x="572" y="426" width="214" height="390" rx="52" fill="#000000"/>
          </g>
          <path d="M436 630 h96 l18 60 h-132 z" fill="\(g)" fill-opacity="\(a * 0.6)"/>
          <rect x="392" y="686" width="184" height="18" rx="9" fill="\(g)" fill-opacity="\(a * 0.6)"/>
          <path d="\(rr(206, 262, 556, 372, 40)) \(rr(230, 286, 508, 324, 22))" fill-rule="evenodd" fill="\(g)" fill-opacity="\(a)"/>
          <path d="\(rr(230, 286, 508, 324, 22))" fill="\(g)" fill-opacity="\(a * 0.42)"/>
          <path d="\(rr(566, 398, 214, 390, 52)) \(rr(588, 420, 170, 346, 34))" fill-rule="evenodd" fill="\(g)" fill-opacity="\(a)"/>
          <path d="\(rr(588, 420, 170, 346, 34))" fill="\(g)" fill-opacity="\(a * 0.62)"/>
          <circle cx="673" cy="446" r="9" fill="\(g)" fill-opacity="\(a)"/>
          <rect x="637" y="742" width="72" height="8" rx="4" fill="\(g)" fill-opacity="\(a)"/>
        </svg>
        """
        return NSImage(data: Data(svg.utf8))
    }

    /// A dark glyph sits on pale glass, which needs only a faint shadow (a strong one muddies it).
    private static func glyphIsDark(_ hex: String) -> Bool {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0
        return Double(v >> 16 & 255) * 0.299 + Double(v >> 8 & 255) * 0.587 + Double(v & 255) * 0.114 < 128
    }

    /// macOS's icon tint colours, by the names it stores.
    private static func tintHex(_ name: String) -> String {
        switch name {
        case "Blue": return "#0A84FF"
        case "Purple": return "#BF5AF2"
        case "Pink": return "#FF375F"
        case "Red": return "#FF453A"
        case "Orange": return "#FF9F0A"
        case "Yellow": return "#FFD60A"
        case "Green": return "#30D158"
        case "Graphite": return "#A2A2A8"
        default:
            // Unknown or custom: the Mac's accent colour.
            let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
            return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
        }
    }

    /// `a` blended towards `b` by `t` (0…1), as hex.
    private static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        func rgb(_ h: String) -> [Double] {
            let v = Int(h.dropFirst(), radix: 16) ?? 0
            return [Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255)]
        }
        let x = rgb(a), y = rgb(b)
        let m = zip(x, y).map { Int(($0 + ($1 - $0) * t).rounded()) }
        return String(format: "#%02X%02X%02X", m[0], m[1], m[2])
    }

    /// `DeskReach --icons <folder>`: writes every style's icon as PNG, to check them without changing settings.
    static func writePreviews(to folder: String) {
        tintName = readSetting().tint
        for (s, dark) in [("Regular", false), ("Regular", true), ("Clear", false), ("Clear", true), ("Tinted", false), ("Tinted", true)] {
            guard let tiff = image(style: s, dark: dark)?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(s)\(dark ? "Dark" : "Light").png"))
        }
    }
}
