import AppKit

/// DeskReach's Dock icon for each of macOS's Icon & widget styles (System Settings ▸ Appearance):
///  - Default: the full-colour icons (AppIcon / AppIconDark in the bundle);
///  - Clear: see-through frosted glass with a white glyph (lighter glass for Light, darker for Dark);
///  - Tinted: the glyph in the chosen tint colour, on a near-black body (Dark) or a pale tinted one (Light).
/// macOS restyles an app's bundled icon for Clear and Tinted by itself, but not an icon the app sets while
/// running, so DeskReach draws those two styles itself, from the same shapes as design/icon.svg.
enum AppIcon {
    /// The style setting, e.g. "RegularDark", "ClearAutomatic", "TintedLight" (read fresh, not cached).
    static var style: String {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return CFPreferencesCopyAppValue("AppleIconAppearanceTheme" as CFString, kCFPreferencesAnyApplication) as? String ?? ""
    }

    static var tintName: String {
        CFPreferencesCopyAppValue("AppleIconAppearanceTintColor" as CFString, kCFPreferencesAnyApplication) as? String ?? ""
    }

    /// A key that changes whenever the icon should change.
    static func key(systemDark: Bool) -> String { "\(style)|\(tintName)|\(systemDark)" }

    static func image(systemDark: Bool) -> NSImage? {
        let s = style
        return image(style: s, dark: s.hasSuffix("Dark") ? true : s.hasSuffix("Light") ? false : systemDark)
    }

    static func image(style s: String, dark: Bool) -> NSImage? {
        // Like macOS's own Clear and Tinted icons: see-through glass that takes on what's behind it, a soft
        // sheen across the top and a light rim, and a light, slightly see-through glyph.
        if s.hasPrefix("Clear") {
            return dark
                ? glass(body: "#000000", bodyAlpha: 0.3, sheen: 0.16, glyph: "#FFFFFF", glyphAlpha: 0.88)
                : glass(body: "#FFFFFF", bodyAlpha: 0.42, sheen: 0.35, glyph: "#26272C", glyphAlpha: 0.78)
        }
        if s.hasPrefix("Tinted") {
            let tint = tintHex(tintName)
            return dark
                ? glass(body: "#000000", bodyAlpha: 0.42, sheen: 0.14, glyph: mix(tint, "#FFFFFF", 0.6), glyphAlpha: 0.8)
                : glass(body: mix(tint, "#FFFFFF", 0.85), bodyAlpha: 0.7, sheen: 0.35, glyph: mix(tint, "#000000", 0.3), glyphAlpha: 0.85)
        }
        return Bundle.main.image(forResource: dark ? "AppIconDark" : "AppIcon")
    }

    private static func rr(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> String {
        "M\(x + r) \(y) h\(w - 2 * r) a\(r) \(r) 0 0 1 \(r) \(r) v\(h - 2 * r) a\(r) \(r) 0 0 1 \(-r) \(r) h\(-(w - 2 * r)) a\(r) \(r) 0 0 1 \(-r) \(-r) v\(-(h - 2 * r)) a\(r) \(r) 0 0 1 \(r) \(-r) z"
    }

    /// The glass icon: body, sheen and rim; the display and phone as frames (rings) with see-through screens,
    /// so whatever is behind the icon shows through everywhere, as on macOS's own icons.
    private static func glass(body: String, bodyAlpha: Double, sheen: Double, glyph g: String, glyphAlpha a: Double) -> NSImage? {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
          <defs>
            <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stop-color="#FFFFFF" stop-opacity="\(sheen)"/>
              <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/>
            </linearGradient>
            <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.38"/>
              <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0.06"/>
              <stop offset="1" stop-color="#FFFFFF" stop-opacity="0.16"/>
            </linearGradient>
          </defs>
          <rect x="100" y="100" width="824" height="824" rx="186" fill="\(body)" fill-opacity="\(bodyAlpha)"/>
          <rect x="100" y="100" width="824" height="824" rx="186" fill="url(#sheen)"/>
          <rect x="102" y="102" width="820" height="820" rx="184" fill="none" stroke="url(#rim)" stroke-width="4"/>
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
        for (s, dark) in [("Regular", false), ("Regular", true), ("Clear", false), ("Clear", true), ("Tinted", false), ("Tinted", true)] {
            guard let tiff = image(style: s, dark: dark)?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(s)\(dark ? "Dark" : "Light").png"))
        }
    }
}
