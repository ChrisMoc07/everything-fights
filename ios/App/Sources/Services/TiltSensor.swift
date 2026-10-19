import CoreMotion
import SwiftUI
import EverythingFightsKit

/// Phone tilt for the foil, -1...1 each way. Views call start/stop so the gyro only runs while
/// a card is on screen.
@MainActor
@Observable
final class TiltSensor {
    private(set) var x: Double = 0   // left/right
    private(set) var y: Double = 0   // toward/away

    private let manager = CMMotionManager()
    private var users = 0
    private var reference: (roll: Double, pitch: Double)?

    var available: Bool { manager.isDeviceMotionAvailable }

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        reference = nil
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let m = motion else { return }
            MainActor.assumeIsolated {
                // zero is however you were holding the phone when the card showed up
                if self.reference == nil { self.reference = (m.attitude.roll, m.attitude.pitch) }
                let r = self.reference!
                let range = 0.45 // radians of tilt for full effect
                self.x = max(-1, min(1, (m.attitude.roll - r.roll) / range))
                self.y = max(-1, min(1, (m.attitude.pitch - r.pitch) / range))
            }
        }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        manager.stopDeviceMotionUpdates()
        x = 0
        y = 0
    }
}
