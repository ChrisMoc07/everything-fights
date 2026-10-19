import CoreHaptics
import UIKit
import EverythingFightsKit

/// Plays haptic patterns. Simple taps on phones without Core Haptics, nothing if you turned them off.
@MainActor
final class Haptics {
    static let shared = Haptics()

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "haptics") }
    }

    private var engine: CHHapticEngine?
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() {}

    private func ensureEngine() -> CHHapticEngine? {
        guard supported else { return nil }
        if let engine { return engine }
        do {
            let e = try CHHapticEngine()
            e.isAutoShutdownEnabled = true
            e.resetHandler = { [weak e] in try? e?.start() }
            try e.start()
            engine = e
            return e
        } catch {
            return nil
        }
    }

    func play(_ beats: [HapticBeat]) {
        guard enabled, !beats.isEmpty else { return }
        guard let engine = ensureEngine() else {
            // no Core Haptics: one tap for the strongest beat
            let peak = beats.map(\.intensity).max() ?? 0.5
            UIImpactFeedbackGenerator(style: peak > 0.7 ? .heavy : (peak > 0.4 ? .medium : .light)).impactOccurred()
            return
        }
        let events: [CHHapticEvent] = beats.map { b in
            let params = [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(b.intensity)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(b.sharpness)),
            ]
            if b.duration > 0 {
                return CHHapticEvent(eventType: .hapticContinuous, parameters: params, relativeTime: b.time, duration: b.duration)
            }
            return CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: b.time)
        }
        do {
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // haptics are a nice-to-have; never let them crash anything
        }
    }

    func play(_ beat: HapticBeat) { play([beat]) }

    func tap(_ intensity: Double = 0.4) { play(HapticBeat(time: 0, intensity: intensity, sharpness: 0.6)) }

    func success() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func warning() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    func selection() {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
