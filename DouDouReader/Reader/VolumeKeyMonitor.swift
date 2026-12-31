#if os(iOS)
import AVFAudio
import MediaPlayer
import SwiftUI
import UIKit

@MainActor
final class VolumeKeyMonitor {
    var onStep: ((Int) -> Void)?
    var isEnabled: Bool = false {
        didSet {
            guard oldValue != isEnabled else { return }
            updateMonitoring()
        }
    }
    var isSuspended: Bool = false {
        didSet {
            guard oldValue != isSuspended else { return }
            updateMonitoring()
        }
    }

    private weak var hostView: UIView?
    private var volumeView: MPVolumeView?
    private var observation: NSKeyValueObservation?
    private var baselineVolume: Float = 0.5
    private var isResetting = false
    private var active = false

    func attach(to view: UIView) {
        hostView = view
        updateMonitoring()
    }

    func detach() {
        stopMonitoring()
        volumeView?.removeFromSuperview()
        volumeView = nil
        hostView = nil
    }

    private func updateMonitoring() {
        if isEnabled && !isSuspended {
            startMonitoring()
        } else {
            stopMonitoring()
        }
    }

    private func startMonitoring() {
        guard !active else { return }
        active = true

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)

        installVolumeViewIfNeeded()

        let current = session.outputVolume
        // 若音量处于极值（0 或 1），微调到安全值防止同方向按键无回调
        if current <= 0.02 {
            baselineVolume = 0.1
            setSliderVolume(baselineVolume)
        } else if current >= 0.98 {
            baselineVolume = 0.9
            setSliderVolume(baselineVolume)
        } else {
            baselineVolume = current
        }

        observation = session.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            let newVol = change.newValue ?? 0
            Task { @MainActor [weak self] in
                self?.handleVolumeChange(to: newVol)
            }
        }
    }

    private func stopMonitoring() {
        guard active else { return }
        active = false
        observation?.invalidate()
        observation = nil
        volumeView?.isHidden = true
    }

    private func installVolumeViewIfNeeded() {
        guard let hostView else { return }
        if let volumeView {
            volumeView.isHidden = false
            if volumeView.superview !== hostView {
                hostView.addSubview(volumeView)
            }
            return
        }
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        hostView.addSubview(view)
        volumeView = view
    }

    private func handleVolumeChange(to newVolume: Float) {
        guard active, isEnabled, !isSuspended else { return }
        if isResetting {
            if abs(newVolume - baselineVolume) < 0.015 {
                isResetting = false
            }
            return
        }

        let delta = newVolume - baselineVolume
        guard abs(delta) > 0.001 else { return }

        // 音量增大 -> 上一页 (-1)；音量减小 -> 下一页 (+1)
        if delta > 0 {
            onStep?(-1)
        } else {
            onStep?(1)
        }

        // 复位滑块，避免连续翻页后触顶或触底失效
        if baselineVolume <= 0.08 || baselineVolume >= 0.92 {
            baselineVolume = 0.5
        }
        setSliderVolume(baselineVolume)
    }

    private func setSliderVolume(_ value: Float) {
        guard let slider = volumeSlider else { return }
        isResetting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self, weak slider] in
            guard let self, let slider else { return }
            slider.value = value
            slider.sendActions(for: .touchUpInside)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.isResetting = false
            }
        }
    }

    private var volumeSlider: UISlider? {
        volumeView?.subviews.compactMap { $0 as? UISlider }.first
    }
}

struct VolumeKeyMonitorView: UIViewRepresentable {
    var isEnabled: Bool
    var isSuspended: Bool
    var onStep: (Int) -> Void

    func makeCoordinator() -> VolumeKeyMonitor {
        VolumeKeyMonitor()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.isHidden = true
        let monitor = context.coordinator
        monitor.onStep = onStep
        monitor.isEnabled = isEnabled
        monitor.isSuspended = isSuspended
        monitor.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let monitor = context.coordinator
        monitor.onStep = onStep
        monitor.isSuspended = isSuspended
        monitor.isEnabled = isEnabled
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: VolumeKeyMonitor) {
        coordinator.detach()
    }
}
#endif
