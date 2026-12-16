import CoreMotion
import Foundation
import WatchKit

/// Lightweight optional vertical-acceleration rep detector for Squats on Apple Watch SE 2.
/// Always paired with manual +1 / Crown adjustments so the user stays in full control.
@MainActor
final class SquatMotionAssist: ObservableObject {
    @Published private(set) var isActive: Bool = false

    private let motionManager = CMMotionManager()
    private var smoothedVertical: Double = 0
    private var sawDescentDip: Bool = false
    private var lastRepTime: Date = .distantPast
    private var onRepDetected: (() -> Void)?

    var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    func start(onRepDetected: @escaping () -> Void) {
        guard motionManager.isDeviceMotionAvailable, !isActive else { return }
        self.onRepDetected = onRepDetected
        self.smoothedVertical = 0
        self.sawDescentDip = false
        self.isActive = true

        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            // Project userAcceleration along gravity vector to isolate vertical movement.
            let g = motion.gravity
            let a = motion.userAcceleration
            let vertical = -(a.x * g.x + a.y * g.y + a.z * g.z)
            self.smoothedVertical = self.smoothedVertical * 0.72 + vertical * 0.28

            let now = Date()
            if self.smoothedVertical < -0.22 {
                self.sawDescentDip = true
            } else if self.sawDescentDip && self.smoothedVertical > 0.24 {
                if now.timeIntervalSince(self.lastRepTime) >= 0.95 {
                    self.lastRepTime = now
                    self.sawDescentDip = false
                    WKInterfaceDevice.current().play(.directionUp)
                    self.onRepDetected?()
                }
            }
        }
    }

    func stop() {
        guard isActive else { return }
        motionManager.stopDeviceMotionUpdates()
        isActive = false
        sawDescentDip = false
        onRepDetected = nil
    }
}
