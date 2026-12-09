import Foundation
import Network

/// One TCP session with the phone: handshake, then a stream of video packets in, control packets out.
final class MirrorConnection {
    enum End { case ended(started: Bool, String) }

    private let conn: NWConnection
    // Video is read and decoded here, off the main thread, so window drags and menus never delay a frame.
    private let queue = DispatchQueue(label: "deskreach.video", qos: .userInteractive)
    private let code: [UInt8]
    private(set) var started = false
    private var finished = false
    var onPacket: ((Wire.In, Int64, Data) -> Void)? // type, capture time (µs, phone clock), payload; on the network queue
    var onEnd: ((End) -> Void)? // called on the main thread

    init(endpoint: NWEndpoint, code: String) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true // send each touch at once, never batched
        tcp.connectionTimeout = 5
        conn = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
        self.code = Array((code + "000000").utf8.prefix(6))
    }

    func start() {
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: self.handshake()
            case .failed(let e), .waiting(let e): self.end(.ended(started: self.started, e.localizedDescription))
            default: break
            }
        }
        conn.start(queue: queue)
    }

    func send(_ d: Data) {
        guard started, !finished else { return }
        conn.send(content: d, completion: .idempotent)
    }

    func close() {
        finished = true
        conn.cancel()
    }

    private func handshake() {
        conn.send(content: Data(Wire.magic + code), completion: .idempotent)
        read(5) { [weak self] d in
            guard let self else { return }
            guard Array(d.prefix(4)) == Wire.magic else { return self.end(.ended(started: false, "That isn't a DeskReach phone.")) }
            guard d[4] == 0 else { return self.end(.ended(started: false, "The phone refused the connection.")) }
            self.started = true
            self.readPacket()
        }
    }

    private func readPacket() {
        read(13) { [weak self] h in
            guard let self, let type = Wire.In(rawValue: h[0]) else { self?.end(.ended(started: true, "Unknown data from the phone.")); return }
            let pts = h[1...8].reduce(Int64(0)) { $0 << 8 | Int64($1) }
            let len = Int(h[9]) << 24 | Int(h[10]) << 16 | Int(h[11]) << 8 | Int(h[12])
            guard len > 0, len < 16 << 20 else { return self.end(.ended(started: true, "Bad packet from the phone.")) }
            self.read(len) { [weak self] body in
                self?.onPacket?(type, pts, body)
                self?.readPacket()
            }
        }
    }

    /// Reads exactly `n` bytes (as a zero-based array-backed Data), or ends the session.
    private func read(_ n: Int, _ then: @escaping (Data) -> Void) {
        conn.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] data, _, _, err in
            guard let self, !self.finished else { return }
            if let data, data.count == n { then(Data(data)) } else {
                self.end(.ended(started: self.started, err?.localizedDescription ?? "The phone closed the connection."))
            }
        }
    }

    private func end(_ e: End) {
        guard !finished else { return }
        finished = true
        conn.cancel()
        DispatchQueue.main.async { self.onEnd?(e) }
    }
}
