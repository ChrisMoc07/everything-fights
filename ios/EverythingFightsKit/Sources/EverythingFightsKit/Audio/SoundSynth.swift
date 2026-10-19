import Foundation

public struct SoundSynth: Sendable {
    public let sampleRate: Double
    /// Nothing goes above this, so two sounds can overlap without clipping.
    public static let peak: Float = 0.7

    public init(sampleRate: Double = 44_100) { self.sampleRate = sampleRate }

    enum Wave: Sendable { case sine, triangle, square, noise }

    struct Voice: Sendable {
        var wave: Wave
        var start: Double           // seconds
        var duration: Double
        var freq: Double            // Hz at the start
        var freqEnd: Double? = nil  // glide target
        var gain: Double = 1
        var attack = 0.005
        var release = 0.08
        var vibrato = 0.0           // depth in semitones
    }

    // Equal-tempered note frequency; A4 = 440, n = semitones from A4.
    static func note(_ n: Double) -> Double { 440 * pow(2, n / 12) }
    // A major-ish palette around C5: bright, friendly.
    static let C5 = note(3), D5 = note(5), E5 = note(7), G5 = note(10), A5 = note(12), B5 = note(14), C6 = note(15), E6 = note(19), G6 = note(22)

    func voices(_ effect: SoundEffect) -> [Voice] {
        typealias V = Voice
        let n = SoundSynth.self
        switch effect {
        case .tap:
            return [V(wave: .sine, start: 0, duration: 0.05, freq: 1400, freqEnd: 900, gain: 0.5, attack: 0.002, release: 0.04)]
        case .toggle:
            return [V(wave: .triangle, start: 0, duration: 0.07, freq: 700, freqEnd: 1100, gain: 0.45, attack: 0.003, release: 0.05)]
        case .revealCharge:
            // a rising hum for the build-up before a reveal
            return [V(wave: .triangle, start: 0, duration: 1.2, freq: 110, freqEnd: 440, gain: 0.45, attack: 0.3, release: 0.25, vibrato: 0.3),
                    V(wave: .sine, start: 0, duration: 1.2, freq: 220, freqEnd: 880, gain: 0.25, attack: 0.4, release: 0.25)]
        case .revealCommon:
            return chord([n.C5, n.E5], at: 0, len: 0.35, gain: 0.5)
        case .revealUncommon:
            return chord([n.C5, n.E5, n.G5], at: 0, len: 0.5, gain: 0.45)
        case .revealRare:
            return arpeggio([n.C5, n.E5, n.G5, n.C6], step: 0.07, len: 0.6, gain: 0.42) + sparkle(at: 0.25, count: 4)
        case .revealEpic:
            return arpeggio([n.C5, n.E5, n.G5, n.B5, n.E6], step: 0.07, len: 0.8, gain: 0.4) + sparkle(at: 0.3, count: 7)
                + [V(wave: .sine, start: 0, duration: 1.0, freq: 65, gain: 0.35, attack: 0.01, release: 0.5)]
        case .revealLegendary:
            return arpeggio([n.C5, n.E5, n.G5, n.C6, n.E6, n.G6], step: 0.08, len: 1.2, gain: 0.38) + sparkle(at: 0.35, count: 12)
                + [V(wave: .sine, start: 0, duration: 1.6, freq: 65, gain: 0.4, attack: 0.01, release: 0.8),
                   V(wave: .noise, start: 0, duration: 0.25, freq: 0, gain: 0.25, attack: 0.001, release: 0.2)]
        case .hit:
            return [V(wave: .noise, start: 0, duration: 0.09, freq: 0, gain: 0.55, attack: 0.001, release: 0.07),
                    V(wave: .sine, start: 0, duration: 0.12, freq: 180, freqEnd: 70, gain: 0.7, attack: 0.001, release: 0.09)]
        case .crit:
            return [V(wave: .noise, start: 0, duration: 0.14, freq: 0, gain: 0.6, attack: 0.001, release: 0.1),
                    V(wave: .sine, start: 0, duration: 0.2, freq: 220, freqEnd: 55, gain: 0.8, attack: 0.001, release: 0.15),
                    V(wave: .square, start: 0.02, duration: 0.12, freq: 1600, freqEnd: 2400, gain: 0.12, attack: 0.002, release: 0.08)]
        case .dodge:
            return [V(wave: .noise, start: 0, duration: 0.16, freq: 0, gain: 0.25, attack: 0.03, release: 0.1),
                    V(wave: .sine, start: 0, duration: 0.16, freq: 900, freqEnd: 1800, gain: 0.2, attack: 0.02, release: 0.1)]
        case .heal:
            return arpeggio([n.G5, n.C6, n.E6], step: 0.06, len: 0.35, gain: 0.3)
        case .shield:
            return [V(wave: .triangle, start: 0, duration: 0.35, freq: 330, gain: 0.4, attack: 0.01, release: 0.25, vibrato: 0.15),
                    V(wave: .sine, start: 0, duration: 0.35, freq: 660, gain: 0.25, attack: 0.02, release: 0.25)]
        case .burn:
            return [V(wave: .noise, start: 0, duration: 0.22, freq: 0, gain: 0.3, attack: 0.02, release: 0.15),
                    V(wave: .sine, start: 0, duration: 0.22, freq: 300, freqEnd: 200, gain: 0.2, attack: 0.02, release: 0.15)]
        case .stun:
            return [V(wave: .square, start: 0, duration: 0.25, freq: 1200, freqEnd: 600, gain: 0.12, attack: 0.002, release: 0.15, vibrato: 1.0)]
        case .faint:
            return [V(wave: .triangle, start: 0, duration: 0.6, freq: 440, freqEnd: 110, gain: 0.45, attack: 0.005, release: 0.3)]
        case .victory:
            return arpeggio([n.C5, n.E5, n.G5], step: 0.11, len: 0.25, gain: 0.4)
                + chord([n.C5, n.E5, n.G5, n.C6], at: 0.36, len: 0.7, gain: 0.38)
                + sparkle(at: 0.4, count: 6)
        case .defeat:
            return [V(wave: .triangle, start: 0, duration: 0.35, freq: n.E5, gain: 0.4, release: 0.2),
                    V(wave: .triangle, start: 0.3, duration: 0.6, freq: n.C5, freqEnd: n.C5 * 0.94, gain: 0.4, release: 0.4)]
        case .coin:
            return [V(wave: .square, start: 0, duration: 0.07, freq: n.B5, gain: 0.16, attack: 0.002, release: 0.04),
                    V(wave: .square, start: 0.06, duration: 0.22, freq: n.E6, gain: 0.16, attack: 0.002, release: 0.18)]
        case .levelUp:
            return arpeggio([n.C5, n.D5, n.E5, n.G5, n.A5, n.C6], step: 0.06, len: 0.5, gain: 0.35) + sparkle(at: 0.3, count: 5)
        case .questDone:
            return arpeggio([n.E5, n.G5, n.C6], step: 0.08, len: 0.4, gain: 0.36)
        case .error:
            return [V(wave: .square, start: 0, duration: 0.12, freq: 220, gain: 0.15, release: 0.06),
                    V(wave: .square, start: 0.14, duration: 0.16, freq: 185, gain: 0.15, release: 0.1)]
        }
    }

    private func chord(_ freqs: [Double], at t: Double, len: Double, gain: Double) -> [Voice] {
        freqs.map { Voice(wave: .triangle, start: t, duration: len, freq: $0, gain: gain / Double(freqs.count).squareRoot(), attack: 0.01, release: len * 0.6) }
    }

    private func arpeggio(_ freqs: [Double], step: Double, len: Double, gain: Double) -> [Voice] {
        freqs.enumerated().map { i, f in
            Voice(wave: .triangle, start: Double(i) * step, duration: len, freq: f, gain: gain, attack: 0.005, release: len * 0.7)
        }
    }

    private func sparkle(at t: Double, count: Int) -> [Voice] {
        var rng = SeededRandom("sparkle-\(count)")
        return (0..<count).map { i in
            Voice(wave: .sine, start: t + Double(i) * 0.05 + rng.unit() * 0.03, duration: 0.12,
                  freq: 2000 + rng.unit() * 2500, gain: 0.08, attack: 0.002, release: 0.1)
        }
    }

    /// Relative loudness, 0...1, before the shared peak.
    static func level(_ e: SoundEffect) -> Double {
        switch e {
        case .tap, .toggle: return 0.5
        case .coin, .stun, .error, .dodge: return 0.6
        case .hit, .heal, .shield, .burn, .questDone: return 0.8
        default: return 1
        }
    }

    /// Mono samples in -peak...peak.
    public func samples(_ effect: SoundEffect) -> [Float] {
        let vs = voices(effect)
        let length = vs.map { $0.start + $0.duration }.max() ?? 0
        let total = Int((length * sampleRate).rounded(.up)) + 1
        var out = [Double](repeating: 0, count: total)
        var noise = SeededRandom("noise-\(effect.rawValue)")
        for v in vs {
            let first = Int(v.start * sampleRate)
            let count = Int(v.duration * sampleRate)
            var phase = 0.0
            for i in 0..<count where first + i < total {
                let t = Double(i) / sampleRate
                let progress = Double(i) / Double(max(count - 1, 1))
                var f = v.freqEnd.map { v.freq * pow($0 / v.freq, progress) } ?? v.freq
                if v.vibrato > 0 { f *= pow(2, v.vibrato * sin(2 * .pi * 6 * t) / 12) }
                phase += f / sampleRate
                phase -= phase.rounded(.down)
                let s: Double
                switch v.wave {
                case .sine: s = sin(2 * .pi * phase)
                case .triangle: s = 1 - 4 * abs(phase - 0.5)
                case .square: s = phase < 0.5 ? 1 : -1
                case .noise: s = noise.unit() * 2 - 1
                }
                // attack, then an exponential-ish release that reaches exactly 0 at the end
                let a = min(1, t / max(v.attack, 1e-4))
                let remaining = v.duration - t
                let r = remaining < v.release ? pow(max(0, remaining / v.release), 2) : 1
                out[first + i] += s * v.gain * a * r
            }
        }
        // every sound is mastered to a fixed level; UI clicks and buzzy square waves sit lower
        let maxAbs = out.map(abs).max() ?? 0
        let scale = maxAbs > 0 ? Double(SoundSynth.peak) * SoundSynth.level(effect) / maxAbs : 1
        return out.map { Float($0 * scale) }
    }

    public func duration(_ effect: SoundEffect) -> Double { Double(samples(effect).count) / sampleRate }

    /// A 16-bit mono PCM WAV file, ready for AVAudioPlayer.
    public func wav(_ effect: SoundEffect) -> Data {
        let pcm = samples(effect).map { Int16(max(-1, min(1, $0)) * 32767) }
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataBytes = UInt32(pcm.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataBytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataBytes)
        for s in pcm { u16(UInt16(bitPattern: s)) }
        return d
    }
}
