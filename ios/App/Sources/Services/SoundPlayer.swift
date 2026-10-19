import AVFoundation
import EverythingFightsKit

/// Plays the synthesized sounds. They're rendered once at launch in the background, then play
/// from memory with no lag. Ambient category, so the silent switch works and music keeps going.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "sound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sound") }
    }

    private var sounds: [SoundEffect: Data] = [:]
    private var playing: [AVAudioPlayer] = []
    private var lastPlayed: [SoundEffect: Date] = [:]
    private var prepared = false

    private init() {}

    func prepare() {
        guard !prepared else { return }
        prepared = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        Task.detached(priority: .utility) {
            let synth = SoundSynth()
            var rendered: [SoundEffect: Data] = [:]
            for e in SoundEffect.allCases { rendered[e] = synth.wav(e) }
            let done = rendered
            await MainActor.run { SoundPlayer.shared.sounds = done }
        }
    }

    func play(_ effect: SoundEffect, volume: Float = 1) {
        guard enabled, let data = sounds[effect] else { return }
        // the same sound twice within 45 ms just sounds like a glitch
        let now = Date()
        if let last = lastPlayed[effect], now.timeIntervalSince(last) < 0.045 { return }
        lastPlayed[effect] = now
        playing.removeAll { !$0.isPlaying }
        guard playing.count < 8, let p = try? AVAudioPlayer(data: data) else { return }
        p.volume = volume
        p.play()
        playing.append(p)
    }
}
