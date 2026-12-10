import Foundation

/// A phone, and the adb connection to use for it right now (the cable when plugged in, otherwise Wi-Fi).
struct Device: Identifiable, Hashable {
    let id: String     // the phone's own serial number, the same over every connection
    let serial: String // the adb connection
    let name: String
    /// Wireless-debugging serials look like "adb-XXXX._adb-tls-connect._tcp" or "192.168.1.5:5555".
    var wireless: Bool { serial.contains("._adb-tls-connect") || serial.contains(":") }
}

/// Lists phones through adb every second, one entry per phone, and runs the adb commands DeskReach needs.
final class DeviceFinder: ObservableObject {
    @Published private(set) var all: [Device] = []
    private var timer: Timer?
    private var hardware: [String: String] = [:] // adb connection → the phone's own serial number
    private var switched = Set<String>() // cable serials already moved to Wi-Fi this session
    private var reconnecting = false

    // shortcut: uses the adb installed on this Mac; bundle platform-tools inside the app before shipping it.
    static let adb: String? = [NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb", "/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
    static let package = "com.mymaclab.deskreach"
    static let serverPort = 27184

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    func device(_ id: String) -> Device? { all.first { $0.id == id } }

    /// Refreshes the list; `then` runs on the main thread once it's updated.
    func poll(then: (() -> Void)? = nil) {
        guard let adb = Self.adb else { then?(); return }
        let known = hardware
        DispatchQueue.global(qos: .utility).async {
            let out = Self.run(adb, ["devices", "-l"]) ?? ""
            let raw = out.split(separator: "\n").dropFirst().compactMap { line -> (serial: String, model: String)? in
                let f = line.split(separator: " ")
                guard f.count >= 2, f[1] == "device" else { return nil }
                let model = f.first { $0.hasPrefix("model:") }.map { $0.dropFirst(6).replacingOccurrences(of: "_", with: " ") }
                return (String(f[0]), model ?? String(f[0]))
            }
            var ids = known
            for r in raw where ids[r.serial] == nil { // which phone is behind this connection (asked once per connection)
                let sn = Self.run(adb, ["-s", r.serial, "shell", "getprop", "ro.serialno"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                ids[r.serial] = sn.isEmpty ? r.serial : sn
            }
            DispatchQueue.main.async {
                self.hardware.merge(ids) { $1 }
                let links = raw.map { Device(id: ids[$0.serial]!, serial: $0.serial, name: $0.model) }
                // One entry per phone; the cable wins when both are there.
                var best: [String: Device] = [:], order: [String] = []
                for l in links {
                    if let b = best[l.id] { if b.wireless && !l.wireless { best[l.id] = l } } else { best[l.id] = l; order.append(l.id) }
                }
                let list = order.map { best[$0]! }
                if self.all != list { self.all = list }
                for d in links where !d.wireless && !self.switched.contains(d.serial) {
                    self.switched.insert(d.serial)
                    DispatchQueue.global(qos: .utility).async { Self.moveToWiFi(d.serial) }
                }
                self.reconnectKnown(except: Set(raw.map(\.serial)))
                then?()
            }
        }
    }

    /// Phones that were plugged in before: adb addresses to reconnect to over Wi-Fi.
    private static var known: [String] {
        get { UserDefaults.standard.stringArray(forKey: "wifiAddresses") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(8)), forKey: "wifiAddresses") }
    }

    private func reconnectKnown(except listed: Set<String>) {
        let missing = Self.known.filter { !listed.contains($0) }
        guard let adb = Self.adb, !missing.isEmpty, !reconnecting else { return }
        reconnecting = true
        DispatchQueue.global(qos: .utility).async {
            for a in missing { _ = Self.run(adb, ["connect", a]) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.reconnecting = false }
        }
    }

    /// While on the cable (so already trusted), switch the phone's adb to also listen on Wi-Fi (port 5555)
    /// and connect to it there, so unplugging keeps the phone in the list. Lasts until the phone restarts.
    private static func moveToWiFi(_ serial: String) {
        guard let adb,
              let out = run(adb, ["-s", serial, "shell", "ip", "-f", "inet", "addr", "show", "wlan0"]),
              let ip = out.components(separatedBy: "inet ").dropFirst().first?.split(separator: "/").first
        else { return }
        let addr = "\(ip):5555"
        if run(adb, ["-s", serial, "shell", "getprop", "service.adb.tcp.port"])?.trimmingCharacters(in: .whitespacesAndNewlines) != "5555" {
            _ = run(adb, ["-s", serial, "tcpip", "5555"]) // adb on the phone restarts; the cable reconnects by itself
            Thread.sleep(forTimeInterval: 2)
        }
        _ = run(adb, ["connect", addr])
        DispatchQueue.main.async { known = known.filter { $0 != addr } + [addr] }
    }

    /// `adb forward` a free Mac port to the DeskReach server's port on the phone; returns the Mac port.
    static func forward(_ serial: String) -> UInt16? {
        guard let adb else { return nil }
        return run(adb, ["-s", serial, "forward", "tcp:0", "tcp:\(serverPort)"])
            .flatMap { UInt16($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// The phone app bundled in this Mac app (android/app/build.gradle.kts versionCode). Keep them in step.
    static let phoneAppVersion = 5

    /// Installs the phone side if it's missing or older than the one bundled (build-app.sh puts it inside).
    static func ensureInstalled(_ serial: String) {
        guard let adb, let apk = Bundle.main.path(forResource: "DeskReach", ofType: "apk") else { return }
        let info = run(adb, ["-s", serial, "shell", "dumpsys", "package", package]) ?? ""
        let installed = info.firstMatch(of: #/versionCode=(\d+)/#).flatMap { Int($0.1) } ?? 0
        guard installed < phoneAppVersion else { return }
        _ = run(adb, ["-s", serial, "install", "-r", apk])
    }

    /// Starts the DeskReach server on the phone as the shell user. It serves one connection, then exits.
    /// With a token it also listens on Wi-Fi, so video can skip adb's tunnel (see Server.kt).
    /// DR_DEBUG_INPUT=1: the phone logs when each touch arrives (/data/local/tmp/deskreach-input.log), and the
    /// Mac when it sends it (~/Library/Logs/DeskReach/input.log), to compare.
    static let debugInput = ProcessInfo.processInfo.environment["DR_DEBUG_INPUT"] == "1"

    static func startServer(_ serial: String, token: String?) -> Process? {
        guard let adb else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: adb)
        p.arguments = ["-s", serial, "shell",
                       (token.map { "DR_TOKEN=\($0) " } ?? "") + (debugInput ? "DR_DEBUG_INPUT=1 " : "")
                       + "CLASSPATH=$(pm path \(package) | cut -d: -f2) app_process / \(package).Server"
                       + (debugInput ? " 2>/data/local/tmp/deskreach-input.log" : "")]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return (try? p.run()) != nil ? p : nil
    }

    /// Ends a server left running on the phone (it would hold the port). The [.] keeps pkill from matching its own shell.
    static func stopServer(_ serial: String) {
        guard let adb else { return }
        _ = run(adb, ["-s", serial, "shell", "pkill -f 'deskreach[.]Server'"])
    }

    /// The phone's Wi-Fi address: from an "ip:port" serial, or asked over adb.
    static func wifiIP(_ serial: String) -> String? {
        let host = serial.split(separator: ":").first.map(String.init) ?? ""
        if host.split(separator: ".").count == 4, host.allSatisfy({ $0.isNumber || $0 == "." }) { return host }
        guard let adb, let out = run(adb, ["-s", serial, "shell", "ip", "-f", "inet", "addr", "show", "wlan0"]) else { return nil }
        return out.components(separatedBy: "inet ").dropFirst().first?.split(separator: "/").first.map(String.init)
    }

    /// The width of the phone's screen in millimetres (pixels ÷ real dpi), for View ▸ Phone Size.
    static func screenWidthMM(_ serial: String) -> CGFloat? {
        guard let adb, let out = run(adb, ["-s", serial, "shell", "dumpsys", "display"]),
              let size = out.firstMatch(of: #/Built-in Screen": uniqueId="[^"]*", (\d+) x \d+/#),
              let dpi = out.firstMatch(of: #/density \d+, ([\d.]+) x [\d.]+ dpi/#),
              let px = Double(size.1), let x = Double(dpi.1), x > 0 else { return nil }
        return CGFloat(px / x * 25.4)
    }

    /// `adb pair` with a pairing address found over mDNS and the code from our QR.
    static func pair(_ address: String, _ code: String) -> Bool {
        guard let adb else { return false }
        return run(adb, ["pair", address, code])?.contains("Successfully paired") == true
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
