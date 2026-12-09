import Foundation

/// A phone adb can reach, over the cable or over Wireless debugging.
struct Device: Identifiable, Hashable {
    let serial: String
    let name: String
    var id: String { serial }
    /// Wireless-debugging serials look like "adb-XXXX._adb-tls-connect._tcp" or "192.168.1.5:5555".
    var wireless: Bool { serial.contains("._adb-tls-connect") || serial.contains(":") }
}

/// Lists phones through adb every 2 seconds, and runs the adb commands DeskReach needs.
final class DeviceFinder: ObservableObject {
    @Published private(set) var all: [Device] = []
    private var timer: Timer?

    // shortcut: uses the adb installed on this Mac; bundle platform-tools inside the app before shipping it.
    static let adb: String? = [NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb", "/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
    static let package = "com.mymaclab.deskreach"
    static let serverPort = 27184

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        guard let adb = Self.adb else { return }
        DispatchQueue.global(qos: .utility).async {
            let out = Self.run(adb, ["devices", "-l"]) ?? ""
            let list = out.split(separator: "\n").dropFirst().compactMap { line -> Device? in
                let f = line.split(separator: " ")
                guard f.count >= 2, f[1] == "device" else { return nil }
                let model = f.first { $0.hasPrefix("model:") }.map { $0.dropFirst(6).replacingOccurrences(of: "_", with: " ") }
                return Device(serial: String(f[0]), name: model ?? String(f[0]))
            }
            DispatchQueue.main.async { if self.all != list { self.all = list } }
        }
    }

    /// `adb forward` a free Mac port to the DeskReach server's port on the phone; returns the Mac port.
    static func forward(_ serial: String) -> UInt16? {
        guard let adb else { return nil }
        return run(adb, ["-s", serial, "forward", "tcp:0", "tcp:\(serverPort)"])
            .flatMap { UInt16($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Installs the phone side if it's missing (the APK is bundled in the app by build-app.sh).
    static func ensureInstalled(_ serial: String) {
        guard let adb, run(adb, ["-s", serial, "shell", "pm", "path", package])?.contains("package:") != true,
              let apk = Bundle.main.path(forResource: "DeskReach", ofType: "apk") else { return }
        _ = run(adb, ["-s", serial, "install", "-r", apk])
    }

    /// Starts the DeskReach server on the phone as the shell user. It serves one connection, then exits.
    static func startServer(_ serial: String) -> Process? {
        guard let adb else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: adb)
        p.arguments = ["-s", serial, "shell",
                       "CLASSPATH=$(pm path \(package) | cut -d: -f2) app_process / \(package).Server"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return (try? p.run()) != nil ? p : nil
    }

    /// `adb pair` with the address and code from the phone's Wireless debugging ▸ Pair device with pairing code.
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
