import CoreMotion
import Foundation
import WatchKit

/// Lightweight optional motion rep detector for Squats (vertical dip/rise) and Push-ups (forearm pitch/accel cycle).
/// Always paired with manual tap / Digital Crown adjustments so counts stay accurate.
@MainActor
final class SquatMotionAssist: ObservableObject {
    @Published private(set) var isActive: Bool = false

    private let motionManager = CMMotionManager()
    private var activeMode: ExerciseMode = .squats
    private var smoothedSignal: Double = 0
    private var sawDip: Bool = false
    private var lastRepTime: Date = .distantPast
    private var onRepDetected: (() -> Void)?

    var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    func start(mode: ExerciseMode = .squats, onRepDetected: @escaping () -> Void) {
        guard motionManager.isDeviceMotionAvailable, !isActive else { return }
        self.activeMode = mode
        self.onRepDetected = onRepDetected
        self.smoothedSignal = 0
        self.sawDip = false
        self.isActive = true

        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let g = motion.gravity
            let a = motion.userAcceleration
            let vertical = -(a.x * g.x + a.y * g.y + a.z * g.z)
            let pitch = motion.attitude.pitch
            Task { @MainActor [weak self] in
                self?.processSample(vertical: vertical, pitch: pitch)
            }
        }
    }

    private func processSample(vertical: Double, pitch: Double) {
        guard isActive else { return }
        let now = Date()
        if activeMode == .pushUps {
            // Push-up wrist subtle tilt + vertical compression rhythm
            let combined = vertical * 0.65 + (pitch * 0.25)
            smoothedSignal = smoothedSignal * 0.76 + combined * 0.24
            if smoothedSignal < -0.14 {
                sawDip = true
            } else if sawDip && smoothedSignal > 0.14 {
                if now.timeIntervalSince(lastRepTime) >= 0.85 {
                    lastRepTime = now
                    sawDip = false
                    WKInterfaceDevice.current().play(.directionUp)
                    onRepDetected?()
                }
            }
        } else {
            // Squat vertical acceleration wave
            smoothedSignal = smoothedSignal * 0.72 + vertical * 0.28
            if smoothedSignal < -0.22 {
                sawDip = true
            } else if sawDip && smoothedSignal > 0.24 {
                if now.timeIntervalSince(lastRepTime) >= 0.95 {
                    lastRepTime = now
                    sawDip = false
                    WKInterfaceDevice.current().play(.directionUp)
                    onRepDetected?()
                }
            }
        }
    }

    func stop() {
        guard isActive else { return }
        motionManager.stopDeviceMotionUpdates()
        isActive = false
        sawDip = false
        onRepDetected = nil
    }
}
