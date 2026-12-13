import Foundation
import Network
import Darwin

/// Scans the iPhone's local Wi-Fi `/24` subnet for devices listening on ADB port 5555.
enum NetworkScanner {
    static func getWiFiIPv4Prefix() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    let parts = ip.split(separator: ".")
                    if parts.count == 4 {
                        return "\(parts[0]).\(parts[1]).\(parts[2])"
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return nil
    }

    static func scanForFireSticks(port: UInt16 = 5555) async -> [String] {
        guard let prefix = getWiFiIPv4Prefix() else { return [] }
        let targets = (1...254).map { "\(prefix).\($0)" }
        var found: [String] = []

        // Probe in batches of 45 to keep iOS socket usage light and fast
        let batchSize = 45
        for start in stride(from: 0, to: targets.count, by: batchSize) {
            let end = min(start + batchSize, targets.count)
            let batch = Array(targets[start..<end])
            let batchResults = await withTaskGroup(of: String?.self) { group in
                for ip in batch {
                    group.addTask {
                        await probe(host: ip, port: port, timeoutSeconds: 0.4) ? ip : nil
                    }
                }
                var hits: [String] = []
                for await result in group {
                    if let ip = result { hits.append(ip) }
                }
                return hits
            }
            found.append(contentsOf: batchResults)
        }

        return found.sorted()
    }

    private static func probe(host: String, port: UInt16, timeoutSeconds: Double) async -> Bool {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.fireremote.probe.\(host)")
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: false)
                return
            }

            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let lock = NSLock()
            var finished = false

            func complete(_ ok: Bool) {
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                conn.stateUpdateHandler = nil
                conn.cancel()
                continuation.resume(returning: ok)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    complete(true)
                case .failed, .cancelled:
                    complete(false)
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                complete(false)
            }
        }
    }
}
