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
        if s.hasPrefix("Clear") {
            // Clear Light: pale frosted glass, dark glyph. Clear Dark: dark frosted glass, white glyph.
            return dark
                ? mono(body: "#000000", bodyAlpha: 0.34, rim: 0.4, glyph: "#FFFFFF", screen: "#000000", screenAlpha: 0.45)
                : mono(body: "#FFFFFF", bodyAlpha: 0.42, rim: 0.85, glyph: "#26272C", screen: "#FFFFFF", screenAlpha: 0.55)
        }
        if s.hasPrefix("Tinted") {
            let tint = tintHex(tintName)
            return dark
                ? mono(body: "#16171A", bodyAlpha: 1, rim: 0.12, glyph: tint, screen: "#16171A", screenAlpha: 1)
                : mono(body: mix(tint, "#FFFFFF", 0.84), bodyAlpha: 1, rim: 0.6, glyph: mix(tint, "#000000", 0.3),
                       screen: mix(tint, "#FFFFFF", 0.84), screenAlpha: 1)
        }
        return Bundle.main.image(forResource: dark ? "AppIconDark" : "AppIcon")
    }

    /// The icon in one colour plus a screen colour: body; the display (frame, screen, stand); the phone (frame,
    /// screen with a soft wash of the glyph colour, so it reads as lit, camera and home bar).
    private static func mono(body: String, bodyAlpha: Double, rim: Double, glyph g: String, screen: String, screenAlpha: Double) -> NSImage? {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
          <rect x="100" y="100" width="824" height="824" rx="186" fill="\(body)" fill-opacity="\(bodyAlpha)"/>
          <rect x="102" y="102" width="820" height="820" rx="184" fill="none" stroke="#FFFFFF" stroke-opacity="\(rim)" stroke-width="4"/>
          <path d="M436 628 h96 l18 62 h-132 z" fill="\(g)" fill-opacity="0.55"/>
          <rect x="392" y="686" width="184" height="18" rx="9" fill="\(g)" fill-opacity="0.55"/>
          <rect x="206" y="262" width="556" height="372" rx="40" fill="\(g)" fill-opacity="0.9"/>
          <rect x="222" y="278" width="524" height="340" rx="26" fill="\(screen)" fill-opacity="\(screenAlpha)"/>
          <rect x="566" y="398" width="214" height="390" rx="52" fill="\(g)"/>
          <rect x="582" y="414" width="182" height="358" rx="38" fill="\(screen)" fill-opacity="\(screenAlpha)"/>
          <rect x="582" y="414" width="182" height="358" rx="38" fill="\(g)" fill-opacity="0.38"/>
          <circle cx="673" cy="440" r="8" fill="\(g)"/>
          <rect x="637" y="748" width="72" height="7" rx="3.5" fill="\(g)"/>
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
