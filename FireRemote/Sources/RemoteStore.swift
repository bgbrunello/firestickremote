import SwiftUI
import UIKit

@MainActor
final class RemoteStore: ObservableObject {
    @Published var status: ConnectionStatus = .disconnected
    @Published var turboActive: Bool = false
    @Published var savedHost: String
    @Published var savedPort: Int
    @Published var hapticsEnabled: Bool
    @Published var isScanning: Bool = false
    @Published var scannedDevices: [String] = []
    @Published var toastMessage: String?

    private let adb = AdbClient()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private var toastTask: Task<Void, Never>?

    init() {
        self.savedHost = UserDefaults.standard.string(forKey: "fireRemoteHost") ?? ""
        let port = UserDefaults.standard.integer(forKey: "fireRemotePort")
        self.savedPort = port > 0 ? port : 5555
        if UserDefaults.standard.object(forKey: "fireRemoteHaptics") == nil {
            self.hapticsEnabled = true
        } else {
            self.hapticsEnabled = UserDefaults.standard.bool(forKey: "fireRemoteHaptics")
        }

        lightImpact.prepare()
        mediumImpact.prepare()

        adb.onStatusChange = { [weak self] newStatus, turbo in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.status = newStatus
                self.turboActive = turbo
                if case .error(let msg) = newStatus {
                    self.showToast(msg)
                }
            }
        }

        if !savedHost.isEmpty {
            connect(host: savedHost, port: savedPort)
        }
    }

    func toggleHaptics() {
        hapticsEnabled.toggle()
        UserDefaults.standard.set(hapticsEnabled, forKey: "fireRemoteHaptics")
        if hapticsEnabled {
            triggerHaptic(heavy: true)
        }
    }

    /// Real native iPhone Taptic Engine vibration (works on ALL iPhones!)
    func triggerHaptic(heavy: Bool = false) {
        guard hapticsEnabled else { return }
        if heavy {
            mediumImpact.impactOccurred(intensity: 0.9)
            mediumImpact.prepare()
        } else {
            lightImpact.impactOccurred(intensity: 0.75)
            lightImpact.prepare()
        }
    }

    func connect(host: String, port: Int = 5555) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("Digite o IP do Fire Stick")
            return
        }
        savedHost = trimmed
        savedPort = port
        UserDefaults.standard.set(trimmed, forKey: "fireRemoteHost")
        UserDefaults.standard.set(port, forKey: "fireRemotePort")
        adb.connect(host: trimmed, port: UInt16(clamping: port))
    }

    func disconnect() {
        adb.disconnect()
        showToast("Desconectado")
    }

    func reconnectIfNeeded() {
        if !savedHost.isEmpty, status == .disconnected {
            adb.connect(host: savedHost, port: UInt16(clamping: savedPort))
        }
    }

    func sendKey(_ key: RemoteKey, heavyHaptic: Bool = false) {
        triggerHaptic(heavy: heavyHaptic || key == .select || key == .home)
        if status != .connected && !savedHost.isEmpty {
            reconnectIfNeeded()
        }
        adb.sendKey(key)
    }

    func sendText(_ text: String) {
        adb.sendText(text)
    }

    func launchApp(_ app: FireApp) {
        triggerHaptic(heavy: true)
        showToast("Abrindo \(app.name)...")
        adb.launchApp(app)
    }

    func scanNetwork() {
        guard !isScanning else { return }
        isScanning = true
        scannedDevices = []
        Task {
            let found = await NetworkScanner.scanForFireSticks(port: 5555)
            self.scannedDevices = found
            self.isScanning = false
            if found.isEmpty {
                self.showToast("Nenhum Fire Stick com ADB encontrado no Wi-Fi")
            }
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled {
                self.toastMessage = nil
            }
        }
    }
}
