import Foundation
import Network

/// Pure Swift ADB-over-TCP client using `NWConnection`.
/// Connects directly from iPhone to Fire TV Stick on port 5555 (no PC required).
final class AdbClient {
    private static let A_CNXN: UInt32 = 0x4e584e43
    private static let A_AUTH: UInt32 = 0x48545541
    private static let A_OPEN: UInt32 = 0x4e45504f
    private static let A_OKAY: UInt32 = 0x59414b4f
    private static let A_CLSE: UInt32 = 0x45534c43
    private static let A_WRTE: UInt32 = 0x45545257

    private static let A_VERSION: UInt32 = 0x01000000
    private static let MAX_PAYLOAD: UInt32 = 256 * 1024

    private static let AUTH_TOKEN: UInt32 = 1
    private static let AUTH_SIGNATURE: UInt32 = 2
    private static let AUTH_RSAPUBLICKEY: UInt32 = 3

    private static let MONKEY_PORT = 1080

    private final class Stream {
        let localId: UInt32
        var remoteId: UInt32 = 0
        let persistent: Bool
        var readyForWrite: Bool = false
        var writeQueue: [Data] = []
        var chunks: Data = Data()
        var onOpen: (() -> Void)?
        var onClose: (() -> Void)?
        var onFinish: ((Result<String, Error>) -> Void)?

        init(localId: UInt32, persistent: Bool) {
            self.localId = localId
            self.persistent = persistent
        }
    }

    var onStatusChange: ((ConnectionStatus, Bool) -> Void)?

    private let queue = DispatchQueue(label: "com.fireremote.adb", qos: .userInteractive)
    private var rsaKey: AndroidRSAKey?
    private var connection: NWConnection?
    private var host: String = ""
    private var port: UInt16 = 5555

    private var status: ConnectionStatus = .disconnected
    private var turboActive: Bool = false
    private var recvBuffer = Data()
    private var sentSignature = false
    private var nextLocalId: UInt32 = 1
    private var streams: [UInt32: Stream] = [:]

    private var shellStream: Stream?
    private var monkeyDaemonStream: Stream?
    private var monkeyStream: Stream?
    private var textCommandQueue: [String] = []
    private var isDrainingTextQueue = false

    init() {
        self.rsaKey = try? AndroidRSAKey()
    }

    // MARK: - Public API

    func connect(host: String, port: UInt16 = 5555) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            notifyStatus(.error("Informe o endereço IP do Fire Stick."))
            return
        }

        queue.async { [weak self] in
            guard let self else { return }
            self.disconnectLocked(emitDisconnected: false)
            self.host = trimmed
            self.port = port
            self.notifyStatus(.connecting)

            let tcpOptions = NWProtocolTCP.Options()
            tcpOptions.noDelay = true
            tcpOptions.enableKeepalive = true
            tcpOptions.keepaliveIdle = 15
            let params = NWParameters(tls: nil, tcp: tcpOptions)

            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                self.notifyStatus(.error("Porta inválida: \(port)"))
                return
            }

            let conn = NWConnection(host: NWEndpoint.Host(trimmed), port: nwPort, using: params)
            self.connection = conn

            conn.stateUpdateHandler = { [weak self] state in
                guard let self, self.connection === conn else { return }
                switch state {
                case .ready:
                    self.sentSignature = false
                    let banner = Data("host::\0".utf8)
                    self.sendPacketLocked(Self.A_CNXN, Self.A_VERSION, Self.MAX_PAYLOAD, banner)
                    self.receiveLoopLocked(conn)

                case .failed(let err):
                    self.cleanupStreamsLocked(error: err)
                    self.connection = nil
                    self.notifyStatus(.error("Erro ao conectar em \(trimmed): \(err.localizedDescription)"))

                case .cancelled:
                    self.cleanupStreamsLocked(error: NSError(domain: "ADB", code: -1))
                    if self.connection === conn {
                        self.connection = nil
                    }
                default:
                    break
                }
            }

            conn.start(queue: self.queue)
        }
    }

    func disconnect() {
        queue.async { [weak self] in
            self?.disconnectLocked(emitDisconnected: true)
        }
    }

    func sendKey(_ key: RemoteKey) {
        queue.async { [weak self] in
            guard let self, self.status == .connected else { return }

            // Volume / Mute: adjust Fire OS media volume + send hardware keyevent (for HDMI-CEC TVs)
            if key == .volumeUp || key == .volumeDown || key == .mute {
                let adj: String
                switch key {
                case .volumeUp: adj = "raise"
                case .volumeDown: adj = "lower"
                default: adj = "mute"
                }
                let volCmd = "cmd media_session volume --show --stream 3 --adj \(adj) 2>/dev/null; input keyevent \(key.androidCode) &\n"
                if let sh = self.shellStream, self.writeToStreamLocked(sh, volCmd) {
                    return
                }
                self.runOneShotShellLocked("cmd media_session volume --show --stream 3 --adj \(adj) 2>/dev/null; input keyevent \(key.androidCode)") { _ in }
                return
            }

            // Keep backspace/enter strictly ordered behind any pending typed characters
            if (key == .backspace || key == .enter || key == .space),
               self.monkeyStream != nil,
               (!self.textCommandQueue.isEmpty || self.isDrainingTextQueue) {
                self.textCommandQueue.append("press \(key.androidName)\n")
                self.drainTextQueueLocked()
                return
            }

            // 1. Ultra-fast Turbo path via Monkey TCP (~5-15ms)
            if let ms = self.monkeyStream, self.writeToStreamLocked(ms, "press \(key.androidName)\n") {
                return
            }

            // 2. Fast fallback via persistent interactive shell
            if let sh = self.shellStream, self.writeToStreamLocked(sh, "input keyevent \(key.androidCode) &\n") {
                return
            }

            // 3. One-shot shell fallback
            self.runOneShotShellLocked("input keyevent \(key.androidCode)") { _ in }
        }
    }

    func sendText(_ rawText: String) {
        // Normalize Portuguese accents to ASCII for Android KeyEvent compatibility
        let folded = rawText.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: .current)
        let clean = String(folded.unicodeScalars.filter { $0.value >= 0x20 && $0.value <= 0x7E })
        guard !clean.isEmpty else { return }

        queue.async { [weak self] in
            guard let self, self.status == .connected else { return }

            // 1. Turbo path via Monkey TCP with 38ms per-character pacing
            // Prevents YouTube TV / Fire OS from dropping characters during fast typing!
            if self.monkeyStream != nil {
                for ch in clean {
                    if ch == " " {
                        self.textCommandQueue.append("press KEYCODE_SPACE\n")
                    } else {
                        self.textCommandQueue.append("type \(ch)\n")
                    }
                }
                self.drainTextQueueLocked()
                return
            }

            // 2. Fallback via ADB shell `input text`
            var escaped = clean
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: " ", with: "%s")
            for special in ["(", ")", "<", ">", "|", ";", "&", "$", "*", "`", "~", "!", "?", "#"] {
                escaped = escaped.replacingOccurrences(of: special, with: "\\\(special)")
            }
            self.runOneShotShellLocked("input text \(escaped)") { _ in }
        }
    }

    private func drainTextQueueLocked() {
        guard !isDrainingTextQueue else { return }
        guard !textCommandQueue.isEmpty, let ms = monkeyStream, status == .connected else {
            textCommandQueue.removeAll()
            return
        }

        isDrainingTextQueue = true
        let cmd = textCommandQueue.removeFirst()
        _ = writeToStreamLocked(ms, cmd)

        // 38ms pacing (~26 chars/sec): fast to the eye, zero dropped letters in YouTube TV
        queue.asyncAfter(deadline: .now() + 0.038) { [weak self] in
            guard let self else { return }
            self.isDrainingTextQueue = false
            self.drainTextQueueLocked()
        }
    }

    func launchApp(_ app: FireApp) {
        queue.async { [weak self] in
            guard let self, self.status == .connected else { return }
            if app.isSettings {
                self.runOneShotShellLocked("am start -a android.settings.SETTINGS") { _ in }
                return
            }
            self.tryLaunchPackagesLocked(app.packages, index: 0)
        }
    }

    func fetchInstalledPackages(completion: @escaping ([String]) -> Void) {
        queue.async { [weak self] in
            guard let self, self.status == .connected else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            self.runOneShotShellLocked("pm list packages -3") { result in
                var packages: [String] = []
                if case .success(let output) = result {
                    for line in output.components(separatedBy: .newlines) {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.hasPrefix("package:") {
                            let pkg = String(trimmed.dropFirst("package:".count))
                            if !pkg.isEmpty { packages.append(pkg) }
                        }
                    }
                }
                DispatchQueue.main.async { completion(packages) }
            }
        }
    }

    private func tryLaunchPackagesLocked(_ packages: [String], index: Int) {
        guard index < packages.count else { return }
        let pkg = packages[index]
        let cmd = "act=$(cmd package resolve-activity --brief \(pkg) 2>/dev/null | tail -n 1); case \"$act\" in */*) am start -n \"$act\" ;; *) monkey -p \(pkg) -c android.intent.category.LAUNCHER 1 ;; esac"
        runOneShotShellLocked(cmd) { [weak self] result in
            guard let self else { return }
            if case .success(let output) = result,
               (output.contains("No activities found") || output.contains("Error")) {
                self.tryLaunchPackagesLocked(packages, index: index + 1)
            }
        }
    }

    // MARK: - Internal Connection & Protocol

    private func disconnectLocked(emitDisconnected: Bool) {
        cleanupStreamsLocked(error: NSError(domain: "ADB", code: 0))
        if let conn = connection {
            conn.stateUpdateHandler = nil
            conn.cancel()
            connection = nil
        }
        recvBuffer.removeAll(keepingCapacity: false)
        sentSignature = false
        turboActive = false
        if emitDisconnected {
            notifyStatus(.disconnected)
        }
    }

    private func cleanupStreamsLocked(error: Error) {
        let all = Array(streams.values)
        streams.removeAll()
        shellStream = nil
        monkeyDaemonStream = nil
        monkeyStream = nil
        textCommandQueue.removeAll()
        isDrainingTextQueue = false
        turboActive = false
        for s in all where !s.persistent {
            s.onFinish?(.failure(error))
            s.onFinish = nil
        }
    }

    private func notifyStatus(_ newStatus: ConnectionStatus) {
        status = newStatus
        let turbo = turboActive
        DispatchQueue.main.async { [weak self] in
            self?.onStatusChange?(newStatus, turbo)
        }
    }

    private func receiveLoopLocked(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, self.connection === conn else { return }
            if let data, !data.isEmpty {
                self.recvBuffer.append(data)
                self.processBufferLocked()
            }
            if isComplete || error != nil {
                self.cleanupStreamsLocked(error: error ?? NSError(domain: "ADB", code: -2))
                self.connection = nil
                if self.status == .connected || self.status == .awaitingAuth {
                    self.notifyStatus(.disconnected)
                }
                return
            }
            self.receiveLoopLocked(conn)
        }
    }

    private func processBufferLocked() {
        while recvBuffer.count >= 24 {
            let cmd = readUInt32LE(recvBuffer, offset: 0)
            let arg0 = readUInt32LE(recvBuffer, offset: 4)
            let arg1 = readUInt32LE(recvBuffer, offset: 8)
            let dataLen = Int(readUInt32LE(recvBuffer, offset: 12))

            guard recvBuffer.count >= 24 + dataLen else { break }

            let payload = recvBuffer.subdata(in: 24..<(24 + dataLen))
            recvBuffer.removeSubrange(0..<(24 + dataLen))

            handlePacketLocked(cmd: cmd, arg0: arg0, arg1: arg1, data: payload)
        }
    }

    private func handlePacketLocked(cmd: UInt32, arg0: UInt32, arg1: UInt32, data: Data) {
        switch cmd {
        case Self.A_AUTH:
            guard arg0 == Self.AUTH_TOKEN, let key = rsaKey else { return }
            if !sentSignature {
                sentSignature = true
                if let sig = try? key.signToken(data) {
                    sendPacketLocked(Self.A_AUTH, Self.AUTH_SIGNATURE, 0, sig)
                }
            } else {
                notifyStatus(.awaitingAuth)
                let pubPayload = Data("\(key.adbPublicKeyBase64) fire-remote@iphone\0".utf8)
                sendPacketLocked(Self.A_AUTH, Self.AUTH_RSAPUBLICKEY, 0, pubPayload)
            }

        case Self.A_CNXN:
            notifyStatus(.connected)
            initFastStreamsLocked()

        case Self.A_OKAY:
            let remoteId = arg0
            let localId = arg1
            if let stream = streams[localId] {
                stream.remoteId = remoteId
                stream.readyForWrite = true
                if let onOpen = stream.onOpen {
                    stream.onOpen = nil
                    onOpen()
                }
                flushStreamWritesLocked(stream)
            }

        case Self.A_WRTE:
            let remoteId = arg0
            let localId = arg1
            if let stream = streams[localId] {
                stream.remoteId = remoteId
                if !stream.persistent {
                    stream.chunks.append(data)
                }
                sendPacketLocked(Self.A_OKAY, localId, remoteId)
            }

        case Self.A_CLSE:
            let remoteId = arg0
            let localId = arg1
            if let stream = streams.removeValue(forKey: localId) {
                sendPacketLocked(Self.A_CLSE, localId, remoteId)
                if stream.persistent {
                    stream.onClose?()
                } else {
                    let output = String(data: stream.chunks, encoding: .utf8) ?? ""
                    stream.onFinish?(.success(output))
                    stream.onFinish = nil
                }
            }

        default:
            break
        }
    }

    // MARK: - Fast Persistent Streams (Shell + Monkey Turbo)

    private func initFastStreamsLocked() {
        // 1. Open persistent interactive shell
        openPersistentStreamLocked("shell:", onOpen: { [weak self] stream in
            self?.shellStream = stream
        }, onClose: { [weak self] stream in
            if self?.shellStream === stream { self?.shellStream = nil }
        })

        // 2. Try existing monkey TCP port 1080; if refused, start monkey daemon and retry
        connectMonkeyLocked { [weak self] success in
            guard let self, !success, self.status == .connected else { return }
            self.openPersistentStreamLocked("shell:monkey --port \(Self.MONKEY_PORT)", onOpen: { [weak self] daemon in
                self?.monkeyDaemonStream = daemon
                self?.retryConnectMonkeyLocked(attemptsLeft: 6)
            }, onClose: { [weak self] daemon in
                if self?.monkeyDaemonStream === daemon { self?.monkeyDaemonStream = nil }
            })
        }
    }

    private func retryConnectMonkeyLocked(attemptsLeft: Int) {
        guard attemptsLeft > 0, status == .connected, monkeyStream == nil else { return }
        queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.status == .connected, self.monkeyStream == nil else { return }
            self.connectMonkeyLocked { success in
                if !success {
                    self.retryConnectMonkeyLocked(attemptsLeft: attemptsLeft - 1)
                }
            }
        }
    }

    private func connectMonkeyLocked(completion: @escaping (Bool) -> Void) {
        var settled = false
        openPersistentStreamLocked("tcp:\(Self.MONKEY_PORT)", onOpen: { [weak self] stream in
            guard let self else { return }
            self.monkeyStream = stream
            self.turboActive = true
            self.notifyStatus(.connected)
            if !settled {
                settled = true
                completion(true)
            }
        }, onClose: { [weak self] stream in
            guard let self else { return }
            if self.monkeyStream === stream {
                self.monkeyStream = nil
                self.turboActive = false
                if self.status == .connected {
                    self.notifyStatus(.connected)
                }
            }
            if !settled {
                settled = true
                completion(false)
            }
        })
    }

    private func openPersistentStreamLocked(
        _ service: String,
        onOpen: @escaping (Stream) -> Void,
        onClose: @escaping (Stream) -> Void
    ) {
        let localId = allocateLocalIdLocked()
        let stream = Stream(localId: localId, persistent: true)
        stream.onOpen = { onOpen(stream) }
        stream.onClose = { onClose(stream) }
        streams[localId] = stream
        sendPacketLocked(Self.A_OPEN, localId, 0, Data("\(service)\0".utf8))
    }

    private func runOneShotShellLocked(_ command: String, completion: @escaping (Result<String, Error>) -> Void) {
        let localId = allocateLocalIdLocked()
        let stream = Stream(localId: localId, persistent: false)
        stream.onFinish = completion
        streams[localId] = stream
        sendPacketLocked(Self.A_OPEN, localId, 0, Data("shell:\(command)\0".utf8))
    }

    private func writeToStreamLocked(_ stream: Stream, _ text: String) -> Bool {
        guard streams[stream.localId] != nil, connection != nil else { return false }
        stream.writeQueue.append(Data(text.utf8))
        flushStreamWritesLocked(stream)
        return true
    }

    private func flushStreamWritesLocked(_ stream: Stream) {
        guard stream.readyForWrite, stream.remoteId != 0, !stream.writeQueue.isEmpty else { return }
        var combined = Data()
        for chunk in stream.writeQueue { combined.append(chunk) }
        stream.writeQueue.removeAll(keepingCapacity: true)
        stream.readyForWrite = false
        sendPacketLocked(Self.A_WRTE, stream.localId, stream.remoteId, combined)
    }

    private func allocateLocalIdLocked() -> UInt32 {
        let id = nextLocalId
        nextLocalId = (nextLocalId >= 0x7fffffff) ? 1 : (nextLocalId + 1)
        return id
    }

    private func sendPacketLocked(_ cmd: UInt32, _ arg0: UInt32, _ arg1: UInt32, _ data: Data = Data()) {
        guard let conn = connection else { return }
        var packet = Data(capacity: 24 + data.count)
        var sum: UInt32 = 0
        for byte in data {
            sum = sum &+ UInt32(byte)
        }
        packet.appendLittleEndian(cmd)
        packet.appendLittleEndian(arg0)
        packet.appendLittleEndian(arg1)
        packet.appendLittleEndian(UInt32(data.count))
        packet.appendLittleEndian(sum)
        packet.appendLittleEndian(cmd ^ 0xffffffff)
        if !data.isEmpty {
            packet.append(data)
        }
        conn.send(content: packet, completion: .idempotent)
    }

    private func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
