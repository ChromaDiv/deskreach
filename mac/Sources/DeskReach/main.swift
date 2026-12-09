import AppKit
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
                    Text("Plug in your Android phone with USB debugging on, or pair it over Wi-Fi below.")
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
            Button("Pair a phone over Wi-Fi…") { pairOverWiFi() }
            if DeviceFinder.adb == nil {
                Text("Cable mode needs adb: brew install android-platform-tools").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
        .frame(width: 380, height: 440)
    }
}

/// Pairs through Android's Wireless debugging (Developer options ▸ Wireless debugging ▸ Pair device with pairing code).
/// After pairing, adb reconnects to the phone by itself whenever both are on the same Wi-Fi.
func pairOverWiFi() {
    let a = NSAlert()
    a.messageText = "Pair a phone over Wi-Fi"
    a.informativeText = "On the phone: Settings ▸ Developer options ▸ Wireless debugging ▸ Pair device with pairing code. Type what it shows."
    let address = NSTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
    address.placeholderString = "IP address & port, e.g. 192.168.1.20:37891"
    let code = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
    code.placeholderString = "Wi-Fi pairing code"
    let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 54))
    box.addSubview(address)
    box.addSubview(code)
    a.accessoryView = box
    a.addButton(withTitle: "Pair")
    a.addButton(withTitle: "Cancel")
    a.window.initialFirstResponder = address
    guard a.runModal() == .alertFirstButtonReturn else { return }
    let addr = address.stringValue.trimmingCharacters(in: .whitespaces), pin = code.stringValue.filter(\.isNumber)
    DispatchQueue.global().async {
        let ok = DeviceFinder.pair(addr, pin)
        DispatchQueue.main.async {
            let r = NSAlert()
            r.messageText = ok ? "Paired" : "Couldn't pair"
            r.informativeText = ok ? "The phone appears in the list in a few seconds while Wireless debugging is on."
                                   : "Check the address and code (the code changes each time the pairing screen opens) and that both are on the same Wi-Fi."
            r.runModal()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let finder = DeviceFinder()
    var picker: NSWindow!
    var mirrors: [MirrorWindowController] = []

    func applicationDidFinishLaunching(_ n: Notification) {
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
        let c = MirrorWindowController(device: d)
        c.onClose = { [weak self, weak c] in
            self?.mirrors.removeAll { $0 === c }
            if self?.mirrors.isEmpty == true { self?.showDevices(nil) }
        }
        mirrors.append(c)
        picker.orderOut(nil)
        c.start()
    }

    private func menu() -> NSMenu {
        func item(_ t: String, _ a: Selector?, _ k: String, _ m: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = m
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
        main.addItem(sub("Phone", [
            item("Home", #selector(VideoView.goHome(_:)), "1"),
            item("Back", #selector(VideoView.goBack(_:)), "2"),
            item("Recent Apps", #selector(VideoView.showRecents(_:)), "3"),
            item("Notifications", #selector(VideoView.showNotifications(_:)), "4"),
            item("Lock Phone", #selector(VideoView.lockPhone(_:)), "l"),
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
