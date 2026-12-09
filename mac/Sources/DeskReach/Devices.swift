import Foundation
import Network

struct Device: Identifiable, Hashable {
    enum Kind: Hashable { case usb(serial: String), wifi(NWEndpoint) }
    let id: String
    let name: String
    let kind: Kind
    var isUSB: Bool { if case .usb = kind { return true }; return false }
}

/// Finds phones: over the cable through adb, and on the network through Bonjour (_deskreach._tcp).
final class DeviceFinder: ObservableObject {
    @Published private(set) var usb: [Device] = []
    @Published private(set) var wifi: [Device] = []
    var all: [Device] { usb + wifi }
    private var browser: NWBrowser?
    private var timer: Timer?

    // shortcut: uses the adb installed on this Mac; bundle platform-tools inside the app before shipping it.
    static let adb: String? = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb", NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    func start() {
        let b = NWBrowser(for: .bonjour(type: "_deskreach._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            self?.wifi = results.compactMap { r -> Device? in
                guard case let .service(name, _, _, _) = r.endpoint else { return nil }
                let shown = name.hasPrefix("DeskReach ") ? String(name.dropFirst(10)) : name
                return Device(id: "wifi:" + name, name: shown, kind: .wifi(r.endpoint))
            }.sorted { $0.name < $1.name }
        }
        b.start(queue: .main)
        browser = b
        pollUSB()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.pollUSB() }
    }

    private func pollUSB() {
        guard let adb = Self.adb else { return }
        DispatchQueue.global(qos: .utility).async {
            let out = Self.run(adb, ["devices", "-l"]) ?? ""
            let list = out.split(separator: "\n").dropFirst().compactMap { line -> Device? in
                let f = line.split(separator: " ")
                guard f.count >= 2, f[1] == "device" else { return nil }
                let serial = String(f[0])
                let model = f.first { $0.hasPrefix("model:") }.map { $0.dropFirst(6).replacingOccurrences(of: "_", with: " ") }
                return Device(id: "usb:" + serial, name: model ?? serial, kind: .usb(serial: serial))
            }
            DispatchQueue.main.async { if self.usb != list { self.usb = list } }
        }
    }

    /// `adb forward` a free Mac port to the phone's DeskReach port; returns the Mac port.
    static func forward(_ serial: String) -> UInt16? {
        guard let adb else { return nil }
        return run(adb, ["-s", serial, "forward", "tcp:0", "tcp:\(Wire.port)"])
            .flatMap { UInt16($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Opens DeskReach on the phone and asks it to start sharing (the phone still shows its consent prompt).
    static func launchApp(_ serial: String) {
        guard let adb else { return }
        _ = run(adb, ["-s", serial, "shell", "am", "start", "-n", "com.mymaclab.deskreach/.MainActivity", "--ez", "autostart", "true"])
    }

    static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
