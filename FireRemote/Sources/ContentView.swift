import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: RemoteStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var useTouchpad = false
    @State private var showSettings = false
    @State private var showKeyboard = false
    @State private var showApps = false

    private let bgColor = Color(red: 0.043, green: 0.043, blue: 0.059)
    private let surfaceColor = Color(red: 0.09, green: 0.09, blue: 0.12)
    private let elevatedColor = Color(red: 0.133, green: 0.133, blue: 0.176)
    private let accentColor = Color(red: 1.0, green: 0.416, blue: 0.0)

    var body: some View {
        ZStack(alignment: .top) {
            bgColor.ignoresSafeArea()

            GeometryReader { geo in
                let h = geo.size.height
                let w = geo.size.width
                let compact = h < 700
                let spacing: CGFloat = compact ? 8 : 11
                let dpadSize: CGFloat = min(w * 0.56, max(164, min(224, h * 0.29)))
                let navHeight: CGFloat = compact ? 46 : 54
                let rowHeight: CGFloat = compact ? 40 : 46
                let shortcutHeight: CGFloat = compact ? 36 : 40

                VStack(spacing: spacing) {
                    topBar(height: compact ? 40 : 44)

                    if store.status == .awaitingAuth {
                        authBanner
                    }

                    Spacer(minLength: 0)

                    modeAndSearchRow

                    if useTouchpad {
                        TouchpadView(height: dpadSize) { key in
                            store.sendKey(key)
                        }
                    } else {
                        DPadView(size: dpadSize, accentColor: accentColor) { key in
                            store.sendKey(key)
                        }
                    }

                    Spacer(minLength: 0)

                    navRow(height: navHeight)
                    mediaRow(height: rowHeight)
                    volumeRow(height: rowHeight)
                    utilityRow(height: rowHeight)
                    shortcutsRow(height: shortcutHeight)
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 10)
                .frame(width: w, height: h)
            }

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(elevatedColor.opacity(0.96), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
                    .padding(.top, 56)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .zIndex(50)
            }

            HardwareVolumeBridge(
                enabled: store.hardwareVolumeEnabled && scenePhase == .active,
                onVolumeUp: { store.sendKey(.volumeUp) },
                onVolumeDown: { store.sendKey(.volumeDown) }
            )
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .environmentObject(store)
        }
        .sheet(isPresented: $showKeyboard) {
            KeyboardSheet()
                .environmentObject(store)
        }
        .sheet(isPresented: $showApps) {
            AppsSheet()
                .environmentObject(store)
        }
    }

    // MARK: - Top Bar

    private func topBar(height: CGFloat) -> some View {
        HStack(spacing: 10) {
            Button {
                store.sendKey(.power, heavyHaptic: true)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.red)
                    .frame(width: height, height: height)
                    .background(surfaceColor, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.09), lineWidth: 1))
            }

            Button {
                store.triggerHaptic()
                showSettings = true
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 9, height: 9)
                        .shadow(color: statusDotColor.opacity(0.7), radius: 4)

                    Text(statusTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.gray)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .padding(.horizontal, 12)
                .background(surfaceColor, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 1))
            }

            Button {
                store.toggleHaptics()
            } label: {
                Image(systemName: store.hapticsEnabled ? "iphone.radiowaves.left.and.right" : "iphone.slash")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(store.hapticsEnabled ? accentColor : .gray)
                    .frame(width: height, height: height)
                    .background(surfaceColor, in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.09), lineWidth: 1))
            }
        }
    }

    private var statusDotColor: Color {
        switch store.status {
        case .connected: return .green
        case .connecting, .awaitingAuth: return .orange
        case .disconnected, .error: return .red
        }
    }

    private var statusTitle: String {
        switch store.status {
        case .connected:
            return "\(store.turboActive ? "⚡ " : "")Fire Stick (\(store.savedHost))"
        case .connecting:
            return "Conectando..."
        case .awaitingAuth:
            return "Autorize na TV..."
        case .error:
            return "Erro de conexão"
        case .disconnected:
            return store.savedHost.isEmpty ? "Conectar Fire Stick" : "Desconectado (\(store.savedHost))"
        }
    }

    private var authBanner: some View {
        HStack(spacing: 10) {
            Text("📺").font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Autorize na TV")
                    .font(.caption.bold())
                    .foregroundColor(.orange)
                Text("Marque \"Sempre permitir\" e clique em Permitir no Fire Stick.")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.9))
            }
            Spacer()
        }
        .padding(10)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.45), lineWidth: 1))
    }

    // MARK: - Mode Switch + Search/Voice

    private var modeAndSearchRow: some View {
        HStack {
            HStack(spacing: 4) {
                modeTab(title: "Botões", selected: !useTouchpad) {
                    store.triggerHaptic()
                    useTouchpad = false
                }
                modeTab(title: "Touchpad", selected: useTouchpad) {
                    store.triggerHaptic()
                    useTouchpad = true
                }
            }
            .padding(3)
            .background(surfaceColor, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 1))

            Spacer()

            Button {
                store.sendKey(.search, heavyHaptic: true)
                showKeyboard = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "mic.fill")
                        .font(.caption2.bold())
                        .foregroundColor(.white)
                        .frame(width: 22, height: 22)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0, green: 0.82, blue: 1), Color(red: 0, green: 0.47, blue: 1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Circle()
                        )
                    Text("Buscar / Voz")
                        .font(.caption.bold())
                        .foregroundColor(Color(red: 0.9, green: 0.97, blue: 1))
                }
                .padding(.leading, 6)
                .padding(.trailing, 11)
                .frame(height: 34)
                .background(Color.cyan.opacity(0.18), in: Capsule())
                .overlay(Capsule().stroke(Color.cyan.opacity(0.45), lineWidth: 1))
            }
        }
    }

    private func modeTab(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(selected ? .white : .gray)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(selected ? elevatedColor : .clear, in: Capsule())
        }
    }

    // MARK: - Navigation, Media, Volume, Utilities, Shortcuts

    private func navRow(height: CGFloat) -> some View {
        HStack(spacing: 10) {
            remoteButton(icon: "arrow.uturn.left", label: "Voltar", height: height) { store.sendKey(.back) }
            remoteButton(icon: "house.fill", label: "Início", tint: accentColor, height: height) { store.sendKey(.home) }
            remoteButton(icon: "line.3.horizontal", label: "Menu", height: height) { store.sendKey(.menu) }
        }
    }

    private func mediaRow(height: CGFloat) -> some View {
        HStack(spacing: 10) {
            compactButton(icon: "backward.fill", height: height) { store.sendKey(.rewind) }
            compactButton(icon: "playpause.fill", height: height) { store.sendKey(.playPause) }
            compactButton(icon: "forward.fill", height: height) { store.sendKey(.fastForward) }
        }
    }

    private func volumeRow(height: CGFloat) -> some View {
        HStack(spacing: 0) {
            RepeatButton(action: { store.sendKey(.volumeDown) }) {
                Image(systemName: "minus")
                    .font(.title3.weight(.medium))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider().background(Color.white.opacity(0.1))
            Button {
                store.sendKey(.mute)
            } label: {
                Image(systemName: "speaker.slash.fill")
                    .font(.body)
                    .foregroundColor(.gray)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider().background(Color.white.opacity(0.1))
            RepeatButton(action: { store.sendKey(.volumeUp) }) {
                Image(systemName: "plus")
                    .font(.title3.weight(.medium))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundColor(.white)
        .frame(height: height)
        .background(surfaceColor, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 1))
    }

    private func utilityRow(height: CGFloat) -> some View {
        HStack(spacing: 10) {
            Button {
                store.triggerHaptic()
                showKeyboard = true
            } label: {
                Label("Teclado", systemImage: "keyboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))
            }

            Button {
                store.triggerHaptic()
                showApps = true
            } label: {
                Label("Apps", systemImage: "square.grid.2x2")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))
            }
        }
    }

    private func shortcutsRow(height: CGFloat) -> some View {
        HStack(spacing: 8) {
            ForEach(store.pinnedApps) { app in
                Button {
                    store.launchApp(app)
                } label: {
                    Text(app.shortName)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .background(app.color.gradient, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.16), lineWidth: 1))
                }
            }
        }
    }

    private func remoteButton(icon: String, label: String, tint: Color = .white, height: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(tint)
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.gray)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(surfaceColor, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.09), lineWidth: 1))
        }
    }

    private func compactButton(icon: String, height: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(surfaceColor, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))
        }
    }
}

// MARK: - Circular D-Pad

private struct DPadView: View {
    let size: CGFloat
    let accentColor: Color
    let onKey: (RemoteKey) -> Void

    var body: some View {
        let okSize = size * 0.38
        let hitMajor = size * 0.44
        let hitMinor = size * 0.29

        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(red: 0.16, green: 0.16, blue: 0.21), Color(red: 0.09, green: 0.09, blue: 0.12)],
                        center: .top,
                        startRadius: 10,
                        endRadius: size * 0.72
                    )
                )
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)

            VStack {
                RepeatButton(action: { onKey(.up) }) {
                    Image(systemName: "chevron.up")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(width: hitMajor, height: hitMinor)
                }
                Spacer()
            }

            VStack {
                Spacer()
                RepeatButton(action: { onKey(.down) }) {
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(width: hitMajor, height: hitMinor)
                }
            }

            HStack {
                RepeatButton(action: { onKey(.left) }) {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(width: hitMinor, height: hitMajor)
                }
                Spacer()
            }

            HStack {
                Spacer()
                RepeatButton(action: { onKey(.right) }) {
                    Image(systemName: "chevron.right")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.white.opacity(0.88))
                        .frame(width: hitMinor, height: hitMajor)
                }
            }

            Button {
                onKey(.select)
            } label: {
                Text("OK")
                    .font(.headline.bold())
                    .foregroundColor(.white)
                    .frame(width: okSize, height: okSize)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.48, blue: 0.1), Color(red: 0.91, green: 0.3, blue: 0.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                    .shadow(color: accentColor.opacity(0.35), radius: 10, y: 4)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Touchpad

private struct TouchpadView: View {
    let height: CGFloat
    let onKey: (RemoteKey) -> Void
    @State private var lastStepLocation: CGPoint?
    @State private var moved = false

    private let stepThreshold: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(red: 0.10, green: 0.10, blue: 0.14))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.14), lineWidth: 1))

            VStack(spacing: 4) {
                Text("Deslize para navegar")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.gray)
                Text("Toque para selecionar")
                    .font(.caption)
                    .foregroundColor(.gray.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if lastStepLocation == nil {
                        lastStepLocation = value.startLocation
                        moved = false
                    }
                    guard let last = lastStepLocation else { return }
                    let dx = value.location.x - last.x
                    let dy = value.location.y - last.y
                    if abs(dx) >= stepThreshold || abs(dy) >= stepThreshold {
                        moved = true
                        if abs(dx) > abs(dy) {
                            onKey(dx > 0 ? .right : .left)
                        } else {
                            onKey(dy > 0 ? .down : .up)
                        }
                        lastStepLocation = value.location
                    }
                }
                .onEnded { _ in
                    if !moved {
                        onKey(.select)
                    }
                    lastStepLocation = nil
                    moved = false
                }
        )
    }
}

// MARK: - Hold-to-Repeat Button

private struct RepeatButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var timer: Timer?
    @State private var isPressing = false

    var body: some View {
        label()
            .contentShape(Rectangle())
            .scaleEffect(isPressing ? 0.9 : 1.0)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressing else { return }
                        isPressing = true
                        action()
                        timer?.invalidate()
                        timer = Timer.scheduledTimer(withTimeInterval: 0.34, repeats: false) { _ in
                            timer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { _ in
                                DispatchQueue.main.async {
                                    action()
                                }
                            }
                        }
                    }
                    .onEnded { _ in
                        isPressing = false
                        timer?.invalidate()
                        timer = nil
                    }
            )
    }
}
