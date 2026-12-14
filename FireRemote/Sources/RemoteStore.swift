import SwiftUI
import UIKit

@MainActor
final class RemoteStore: ObservableObject {
    @Published var status: ConnectionStatus = .disconnected
    @Published var turboActive: Bool = false
    @Published var savedHost: String
    @Published var savedPort: Int
    @Published var hapticsEnabled: Bool
    @Published var hardwareVolumeEnabled: Bool
    @Published var isScanning: Bool = false
    @Published var scannedDevices: [String] = []
    @Published var allApps: [FireApp] = FireApp.catalog
    @Published var pinnedAppIds: [String]
    @Published var isLoadingApps: Bool = false
    @Published var toastMessage: String?

    private let adb = AdbClient()
    private var toastTask: Task<Void, Never>?

    private static let discoveredAppsKey = "fireRemoteDiscoveredApps"
    private static let pinnedAppsKey = "fireRemotePinnedApps"

    var pinnedApps: [FireApp] {
        let resolved = pinnedAppIds.compactMap { id in
            allApps.first(where: { $0.id == id })
        }
        return resolved.isEmpty ? Array(FireApp.catalog.prefix(4)) : resolved
    }

    init() {
        self.savedHost = UserDefaults.standard.string(forKey: "fireRemoteHost") ?? ""
        let port = UserDefaults.standard.integer(forKey: "fireRemotePort")
        self.savedPort = port > 0 ? port : 5555

        if UserDefaults.standard.object(forKey: "fireRemoteHaptics") == nil {
            self.hapticsEnabled = true
        } else {
            self.hapticsEnabled = UserDefaults.standard.bool(forKey: "fireRemoteHaptics")
        }

        if UserDefaults.standard.object(forKey: "fireRemoteHardwareVolume") == nil {
            self.hardwareVolumeEnabled = true
        } else {
            self.hardwareVolumeEnabled = UserDefaults.standard.bool(forKey: "fireRemoteHardwareVolume")
        }

        if let savedPins = UserDefaults.standard.stringArray(forKey: Self.pinnedAppsKey), !savedPins.isEmpty {
            self.pinnedAppIds = savedPins
        } else {
            self.pinnedAppIds = FireApp.defaultPinnedIds
        }

        // Load previously discovered apps if any
        if let data = UserDefaults.standard.data(forKey: Self.discoveredAppsKey),
           let decoded = try? JSONDecoder().decode([FireApp].self, from: data) {
            self.allApps = Self.mergeApps(catalog: FireApp.catalog, discovered: decoded)
        }

        adb.onStatusChange = { [weak self] newStatus, turbo in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasConnected = (self.status == .connected)
                self.status = newStatus
                self.turboActive = turbo
                if case .error(let msg) = newStatus {
                    self.showToast(msg)
                }
                if newStatus == .connected && !wasConnected {
                    self.refreshInstalledApps(silent: true)
                }
            }
        }

        if !savedHost.isEmpty {
            connect(host: savedHost, port: savedPort)
        }
    }

    private static func mergeApps(catalog: [FireApp], discovered: [FireApp]) -> [FireApp] {
        var result = catalog
        var seenIds = Set(catalog.map(\.id))
        var seenPackages = Set(catalog.flatMap(\.packages))

        for app in discovered {
            if seenIds.contains(app.id) { continue }
            if app.packages.contains(where: { seenPackages.contains($0) }) { continue }
            result.append(app)
            seenIds.insert(app.id)
            for p in app.packages { seenPackages.insert(p) }
        }
        return result
    }

    func toggleHaptics() {
        hapticsEnabled.toggle()
        UserDefaults.standard.set(hapticsEnabled, forKey: "fireRemoteHaptics")
        if hapticsEnabled {
            triggerHaptic(heavy: true)
        }
    }

    func setHardwareVolumeEnabled(_ enabled: Bool) {
        hardwareVolumeEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "fireRemoteHardwareVolume")
    }

    /// Real native iPhone Taptic Engine vibration (created on-demand so it always attaches to the active scene)
    func triggerHaptic(heavy: Bool = false) {
        guard hapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: heavy ? .heavy : .rigid)
        generator.prepare()
        generator.impactOccurred(intensity: 1.0)
    }

    func isPinned(_ app: FireApp) -> Bool {
        pinnedAppIds.contains(app.id)
    }

    func togglePin(_ app: FireApp) {
        triggerHaptic(heavy: true)
        if let idx = pinnedAppIds.firstIndex(of: app.id) {
            if pinnedAppIds.count <= 1 {
                showToast("Mantenha pelo menos 1 atalho fixo")
                return
            }
            pinnedAppIds.remove(at: idx)
            showToast("\(app.name) removido dos atalhos")
        } else {
            if pinnedAppIds.count >= 4 {
                pinnedAppIds.removeFirst()
            }
            pinnedAppIds.append(app.id)
            showToast("\(app.name) fixado nos atalhos ★")
        }
        UserDefaults.standard.set(pinnedAppIds, forKey: Self.pinnedAppsKey)
    }

    func refreshInstalledApps(silent: Bool = false) {
        guard status == .connected, !isLoadingApps else { return }
        isLoadingApps = true
        adb.fetchInstalledPackages { [weak self] packages in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isLoadingApps = false
                let discovered = packages
                    .map { FireApp.fromDiscoveredPackage($0) }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                self.allApps = Self.mergeApps(catalog: FireApp.catalog, discovered: discovered)
                if let encoded = try? JSONEncoder().encode(discovered) {
                    UserDefaults.standard.set(encoded, forKey: Self.discoveredAppsKey)
                }
                if !silent {
                    self.showToast("\(packages.count) apps encontrados no Fire Stick")
                }
            }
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
