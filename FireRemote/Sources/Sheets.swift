import SwiftUI

// MARK: - Settings / Connection Sheet

struct SettingsSheet: View {
    @EnvironmentObject var store: RemoteStore
    @Environment(\.dismiss) private var dismiss

    @State private var hostText = ""
    @State private var portText = "5555"

    var body: some View {
        NavigationView {
            List {
                Section("Buscar automaticamente no Wi-Fi") {
                    Button {
                        store.triggerHaptic()
                        store.scanNetwork()
                    } label: {
                        HStack {
                            if store.isScanning {
                                ProgressView().padding(.trailing, 6)
                                Text("Buscando Fire Stick na rede...")
                            } else {
                                Image(systemName: "magnifyingglass")
                                Text("Buscar Fire Stick no Wi-Fi")
                            }
                        }
                    }
                    .disabled(store.isScanning)

                    ForEach(store.scannedDevices, id: \.self) { ip in
                        Button {
                            store.triggerHaptic(heavy: true)
                            hostText = ip
                            store.connect(host: ip, port: Int(portText) ?? 5555)
                            dismiss()
                        } label: {
                            HStack {
                                Text("📺 \(ip):5555")
                                    .foregroundColor(.primary)
                                Spacer()
                                Text("Conectar")
                                    .font(.caption.bold())
                                    .foregroundColor(.green)
                            }
                        }
                    }
                }

                Section("Conexão manual") {
                    TextField("IP do Fire Stick (ex: 192.168.0.105)", text: $hostText)
                        .keyboardType(.decimalPad)
                        .autocorrectionDisabled()
                    TextField("Porta ADB", text: $portText)
                        .keyboardType(.numberPad)

                    Button("Conectar") {
                        store.triggerHaptic(heavy: true)
                        store.connect(host: hostText, port: Int(portText) ?? 5555)
                        dismiss()
                    }
                    .foregroundColor(.orange)
                    .fontWeight(.semibold)

                    if store.status == .connected || store.status == .awaitingAuth {
                        Button("Desconectar", role: .destructive) {
                            store.disconnect()
                            dismiss()
                        }
                    }
                }

                Section("Preferências") {
                    Toggle("Botões laterais de volume do iPhone", isOn: Binding(
                        get: { store.hardwareVolumeEnabled },
                        set: { store.setHardwareVolumeEnabled($0) }
                    ))
                    .tint(.orange)
                }

                Section("Como ativar a Depuração ADB no Fire Stick") {
                    Text("1. Configurações → Meu Fire TV → Sobre\n2. Clique 7 vezes no nome do Fire TV Stick\n3. Volte → Opções para desenvolvedores → ative Depuração ADB\n4. Na primeira conexão, marque \"Sempre permitir\" e clique em Permitir na TV.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Conectar Fire Stick")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
            .onAppear {
                hostText = store.savedHost
                portText = String(store.savedPort)
            }
        }
    }
}

// MARK: - Live Keyboard Sheet

struct KeyboardSheet: View {
    @EnvironmentObject var store: RemoteStore
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var lastSentText = ""
    @State private var liveTyping = true
    @State private var debounceTask: Task<Void, Never>?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                HStack {
                    Text("⚡ Cada letra vai na hora para o YouTube / TV")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Toggle("Ao vivo", isOn: $liveTyping)
                        .labelsHidden()
                        .tint(.orange)
                }

                TextField("Digite ou use o 🎙️ do teclado do iPhone...", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($isFocused)
                    .onChange(of: text) { newValue in
                        handleTextChange(newValue)
                    }
                    .onSubmit {
                        submitSearch()
                    }

                HStack(spacing: 10) {
                    Button {
                        debounceTask?.cancel()
                        if liveTyping { flushLiveDiff(current: text) }
                        store.sendKey(.backspace)
                        if !text.isEmpty {
                            text.removeLast()
                            lastSentText = text
                        }
                    } label: {
                        Label("Apagar", systemImage: "delete.left")
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if !liveTyping {
                        Button("Enviar") {
                            if !text.isEmpty {
                                store.sendText(text)
                                text = ""
                                lastSentText = ""
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        submitSearch()
                    } label: {
                        Label("Buscar", systemImage: "magnifyingglass")
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Color.orange.gradient, in: RoundedRectangle(cornerRadius: 12))
                    }
                }

                Spacer()
            }
            .padding(20)
            .navigationTitle("Teclado para a TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    isFocused = true
                }
            }
        }
    }

    private func handleTextChange(_ current: String) {
        guard liveTyping else {
            lastSentText = current
            return
        }

        // Wait 220ms after rapid typing before sending diff so fast keystrokes
        // batch cleanly without flooding the Fire Stick input queue.
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                flushLiveDiff(current: current)
            }
        }
    }

    private func flushLiveDiff(current: String) {
        let oldChars = Array(lastSentText)
        let newChars = Array(current)
        var common = 0
        let minLen = min(oldChars.count, newChars.count)
        while common < minLen && oldChars[common] == newChars[common] {
            common += 1
        }

        let toDelete = oldChars.count - common
        let toAdd = String(newChars[common...])

        for _ in 0..<toDelete {
            store.sendKey(.backspace)
        }
        if !toAdd.isEmpty {
            store.sendText(toAdd)
        }
        lastSentText = current
    }

    private func submitSearch() {
        debounceTask?.cancel()
        if liveTyping {
            flushLiveDiff(current: text)
            store.sendKey(.enter, heavyHaptic: true)
        } else {
            if !text.isEmpty { store.sendText(text) }
            store.sendKey(.enter, heavyHaptic: true)
        }
        text = ""
        lastSentText = ""
        dismiss()
    }
}

// MARK: - Apps Sheet (All Installed Fire Stick Apps + Custom 4 Pinned Shortcuts)

struct AppsSheet: View {
    @EnvironmentObject var store: RemoteStore
    @Environment(\.dismiss) private var dismiss

    @State private var searchQuery = ""

    private var filteredApps: [FireApp] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return store.allApps }
        return store.allApps.filter {
            $0.name.localizedCaseInsensitiveContains(q) ||
            $0.packages.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        Image(systemName: "star.fill")
                            .foregroundColor(.orange)
                        Text("Toque na ★ para escolher seus 4 atalhos fixos (\(store.pinnedAppIds.count)/4)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Aplicativos (\(filteredApps.count))") {
                    ForEach(filteredApps) { app in
                        HStack(spacing: 12) {
                            Button {
                                store.launchApp(app)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Text(app.shortName)
                                        .font(.caption2.bold())
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.55)
                                        .frame(width: 42, height: 38)
                                        .background(app.color.gradient, in: RoundedRectangle(cornerRadius: 10))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(app.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        if app.id.hasPrefix("pkg:"), let pkg = app.packages.first {
                                            Text(pkg)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.togglePin(app)
                            } label: {
                                Image(systemName: store.isPinned(app) ? "star.fill" : "star")
                                    .font(.body)
                                    .foregroundColor(store.isPinned(app) ? .orange : .gray)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .searchable(text: $searchQuery, prompt: "Buscar app instalado...")
            .navigationTitle("Aplicativos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        store.triggerHaptic()
                        store.refreshInstalledApps(silent: false)
                    } label: {
                        if store.isLoadingApps {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isLoadingApps)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
            .onAppear {
                if store.allApps.count <= FireApp.catalog.count {
                    store.refreshInstalledApps(silent: true)
                }
            }
        }
    }
}
