import AppKit
import CoreImage
import SwiftUI

if CommandLine.arguments.contains("--selftest") {
    selfTest()
    exit(0)
}

struct PickerView: View {
    @ObservedObject var finder: DeviceFinder
    let connect: (Device) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose a phone").font(.title2.weight(.semibold))
            if finder.all.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Looking for phones…").font(.headline)
                    Text("Plug in your Android phone with USB debugging on. After that it also works over Wi-Fi, until the phone restarts. Or pair over Wi-Fi with a QR code below.")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(finder.all) { d in
                    Button { connect(d) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: d.wireless ? "wifi" : "cable.connector").frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.name).font(.body.weight(.medium))
                                Text(d.wireless ? "Wi-Fi" : "Cable").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary))
                }
            }
            Button("Pair a phone over Wi-Fi…") { QRPairing.show() }
            if DeviceFinder.adb == nil {
                Text("Cable mode needs adb: brew install android-platform-tools").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
        .frame(width: 380, height: 440)
    }
}

/// Wireless-debugging pairing by QR code, as Android Studio does it: the phone scans
/// "WIFI:T:ADB;S:<name>;P:<code>;;", then announces <name> over mDNS (_adb-tls-pairing) and we `adb pair` it.
/// After pairing, adb reconnects to the phone by itself whenever Wireless debugging is on.
final class QRPairing: NSObject, NSWindowDelegate {
    static var current: QRPairing?
    private let window: NSWindow
    private let label = NSTextField(wrappingLabelWithString: "")
    private let name = "DeskReach-" + String((0..<6).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
    private let code = String(format: "%06d", Int.random(in: 0...999_999))
    private var timer: Timer?
    private var busy = false

    static func show() {
        current?.window.close()
        current = QRPairing()
    }

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 430), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Pair over Wi-Fi"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let qr = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("WIFI:T:ADB;S:\(name);P:\(code);;".utf8)])!
            .outputImage!.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let cg = CIContext().createCGImage(qr, from: qr.extent)!
        let image = NSImageView(image: NSImage(cgImage: cg, size: NSSize(width: 260, height: 260)))
        image.frame = NSRect(x: 40, y: 130, width: 260, height: 260)
        label.frame = NSRect(x: 20, y: 20, width: 300, height: 100)
        label.alignment = .center
        label.stringValue = "On the phone: Settings ▸ Developer options ▸ Wireless debugging ▸ Pair device with QR code, then scan this. Keep the phone on the same Wi-Fi as this Mac."
        window.contentView?.addSubview(image)
        window.contentView?.addSubview(label)
        window.center()
        window.makeKeyAndOrderFront(nil)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
    }

    private func look() {
        guard !busy, let adb = DeviceFinder.adb else { return }
        busy = true
        let name = name, code = code
        DispatchQueue.global().async {
            let line = DeviceFinder.run(adb, ["mdns", "services"])?.split(separator: "\n")
                .first { $0.contains(name) && $0.contains("_adb-tls-pairing") }
            let paired = line.flatMap { $0.split(whereSeparator: \.isWhitespace).last }.map { DeviceFinder.pair(String($0), code) }
            DispatchQueue.main.async {
                self.busy = false
                guard let paired else { return }
                self.timer?.invalidate()
                self.label.stringValue = paired ? "Paired. The phone appears in the list in a few seconds."
                                                : "Pairing failed. Close this window and try again."
                if paired { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.window.close() } }
            }
        }
    }

    func windowWillClose(_ n: Notification) {
        timer?.invalidate()
        if QRPairing.current === self { QRPairing.current = nil }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let finder = DeviceFinder()
    var picker: NSWindow!
    var mirrors: [MirrorWindowController] = []

    private var appearanceWatch: NSKeyValueObservation?

    /// Light or dark app icon, following the system appearance while DeskReach runs (Dock, app switcher).
    /// shortcut: Finder and Launchpad keep the light icon; an asset catalog with both (compiled by Xcode's
    /// actool) would switch those too.
    private func matchIconToAppearance() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSApp.applicationIconImage = Bundle.main.image(forResource: dark ? "AppIconDark" : "AppIcon")
    }

    func applicationWillFinishLaunching(_ n: Notification) {
        // macOS adds "Enter Full Screen" to any menu called View; DeskReach has no full screen (like iPhone Mirroring).
        UserDefaults.standard.set(false, forKey: "NSFullScreenMenuItemEverywhere")
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        matchIconToAppearance()
        appearanceWatch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.matchIconToAppearance() }
        }
        NSApp.mainMenu = menu()
        picker = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 440),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        picker.title = "DeskReach"
        picker.isReleasedWhenClosed = false
        picker.contentView = NSHostingView(rootView: PickerView(finder: finder) { [weak self] in self?.connect($0) })
        picker.center()
        picker.makeKeyAndOrderFront(nil)
        finder.start()
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showDevices(nil) }
        return true
    }

    @objc func showDevices(_ s: Any?) { picker.makeKeyAndOrderFront(nil) }

    func connect(_ d: Device) {
        if let open = mirrors.first(where: { $0.device.id == d.id }) { return open.window.makeKeyAndOrderFront(nil) }
        let c = MirrorWindowController(device: d, finder: finder)
        c.onClose = { [weak self, weak c] in
            self?.mirrors.removeAll { $0 === c }
            if self?.mirrors.isEmpty == true { self?.showDevices(nil) }
        }
        mirrors.append(c)
        picker.orderOut(nil)
        c.start()
    }

    private func menu() -> NSMenu {
        func item(_ t: String, _ a: Selector?, _ k: String, _ m: NSEvent.ModifierFlags = .command, icon: String? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = m
            if let icon { i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
            return i
        }
        func sub(_ t: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let top = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            top.submenu = NSMenu(title: t)
            items.forEach { top.submenu!.addItem($0) }
            return top
        }
        let main = NSMenu()
        main.addItem(sub("DeskReach", [
            item("Hide DeskReach", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            item("Quit DeskReach", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(sub("Edit", [item("Paste to Phone", #selector(VideoView.paste(_:)), "v")]))
        // Laid out like iPhone Mirroring's View menu: the phone's places first, then sizes.
        // ⌘= works as Zoom In too (no Shift needed), as in Safari and other Mac apps.
        let zoomInEqual = item("Zoom In", #selector(VideoView.zoomIn(_:)), "=")
        zoomInEqual.isHidden = true
        zoomInEqual.allowsKeyEquivalentWhenHidden = true
        main.addItem(sub("View", [
            item("Home Screen", #selector(VideoView.goHome(_:)), "1", icon: "circle"),
            item("Recent Apps", #selector(VideoView.showRecents(_:)), "2", icon: "square.on.square"),
            item("App Drawer", #selector(VideoView.showApps(_:)), "3", icon: "square.grid.3x3.fill"),
            item("Notifications & Quick Settings", #selector(VideoView.showNotifications(_:)), "4", icon: "switch.2"),
            item("Back", #selector(VideoView.goBack(_:)), "[", icon: "arrowtriangle.backward"),
            .separator(),
            item("Lock Phone", #selector(VideoView.lockPhone(_:)), "l", icon: "lock"),
            item("Turn Phone Screen Off or On", #selector(VideoView.togglePhoneScreen(_:)), "b", icon: "iphone.slash"),
            .separator(),
            item("Phone Size", #selector(VideoView.phoneSize(_:)), "9"),
            .separator(),
            item("Actual Size", #selector(VideoView.actualSize(_:)), "0"),
            item("Zoom In", #selector(VideoView.zoomIn(_:)), "+"),
            zoomInEqual,
            item("Zoom Out", #selector(VideoView.zoomOut(_:)), "-"),
            .separator(),
            item("Devices", #selector(AppDelegate.showDevices(_:)), "d"),
        ]))
        main.addItem(sub("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        return main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
