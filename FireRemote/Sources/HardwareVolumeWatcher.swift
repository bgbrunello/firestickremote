import SwiftUI
import AVFoundation
import MediaPlayer

/// Intercepts physical iPhone side volume buttons (`+` / `−`) while the app is active
/// and routes them to Fire Stick Volume Up / Volume Down.
final class HardwareVolumeController {
    var onVolumeUp: (() -> Void)?
    var onVolumeDown: (() -> Void)?

    private var observation: NSKeyValueObservation?
    private weak var volumeSlider: UISlider?
    private var isActive = false
    private var isResetting = false
    private var lastVolume: Float = 0.5

    func attach(volumeView: MPVolumeView) {
        self.volumeSlider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider
    }

    func start() {
        guard !isActive else { return }
        isActive = true

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // ignore audio session errors
        }

        lastVolume = session.outputVolume
        // Keep baseline away from 0.0 / 1.0 extremes so both + and - always fire
        if lastVolume < 0.15 || lastVolume > 0.85 {
            resetToMidpoint()
        }

        observation = session.observe(\.outputVolume, options: [.new, .old]) { [weak self] _, change in
            guard let self, self.isActive, !self.isResetting else { return }
            guard let newVal = change.newValue else { return }
            let prevVal = change.oldValue ?? self.lastVolume
            guard abs(newVal - prevVal) > 0.001 else { return }

            let goingUp = newVal > prevVal
            self.lastVolume = newVal

            DispatchQueue.main.async {
                if goingUp {
                    self.onVolumeUp?()
                } else {
                    self.onVolumeDown?()
                }
                self.resetToMidpoint()
            }
        }
    }

    func stop() {
        isActive = false
        observation?.invalidate()
        observation = nil
    }

    private func resetToMidpoint() {
        guard let slider = volumeSlider else { return }
        isResetting = true
        lastVolume = 0.5
        DispatchQueue.main.async { [weak self] in
            slider.setValue(0.5, animated: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self?.isResetting = false
            }
        }
    }
}

/// Invisible SwiftUI bridge that mounts `MPVolumeView` (suppresses the iOS HUD
/// and enables resetting the slider so physical volume buttons work indefinitely).
struct HardwareVolumeBridge: UIViewRepresentable {
    let enabled: Bool
    let onVolumeUp: () -> Void
    let onVolumeDown: () -> Void

    func makeCoordinator() -> HardwareVolumeController {
        HardwareVolumeController()
    }

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.alpha = 0.01
        context.coordinator.attach(volumeView: view)
        context.coordinator.onVolumeUp = onVolumeUp
        context.coordinator.onVolumeDown = onVolumeDown
        if enabled {
            context.coordinator.start()
        }
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        context.coordinator.attach(volumeView: uiView)
        context.coordinator.onVolumeUp = onVolumeUp
        context.coordinator.onVolumeDown = onVolumeDown
        if enabled {
            context.coordinator.start()
        } else {
            context.coordinator.stop()
        }
    }

    static func dismantleUIView(_ uiView: MPVolumeView, coordinator: HardwareVolumeController) {
        coordinator.stop()
    }
}
