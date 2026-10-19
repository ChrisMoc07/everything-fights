import SwiftUI
import EverythingFightsKit

// The Swift side of Shaders.metal. All of these turn off with Reduce Motion.

/// Rarity foil on the GPU: iridescent bands, glare and glints that follow `tilt` (-1...1).
struct HoloShader: ViewModifier {
    let strength: Double
    let tilt: CGPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if strength <= 0 {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { tl in
                let time = Float(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 600))
                let s = Float(strength)
                let tx = Float(tilt.x), ty = Float(tilt.y)
                content.visualEffect { view, proxy in
                    view.colorEffect(ShaderLibrary.holoFoil(.float2(proxy.size), .float2(tx, ty), .float(time), .float(s)))
                }
            }
        }
    }
}

/// A ripple that races outward. Bump `trigger` to fire one from `origin`.
struct ShockwaveEffect: ViewModifier {
    let trigger: Int
    var origin: UnitPoint = .center
    var amplitude: Double = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: start == nil)) { tl in
            let progress = start.map { min(1, tl.date.timeIntervalSince($0) / 0.75) } ?? 1
            let ox = origin.x, oy = origin.y
            let amp = Float(amplitude)
            content.visualEffect { view, proxy in
                view.distortionEffect(
                    ShaderLibrary.shockwave(.float2(proxy.size.width * ox, proxy.size.height * oy), .float(Float(progress)), .float(amp)),
                    maxSampleOffset: CGSize(width: 24, height: 24),
                    isEnabled: progress < 1
                )
            }
        }
        .onChange(of: trigger) { _, _ in
            guard !reduceMotion else { return }
            start = Date()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                start = nil
            }
        }
    }
}

/// Heat shimmer for fire arenas.
struct HeatHaze: ViewModifier {
    var amount: Double = 2.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                let time = Float(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 600))
                let a = Float(amount)
                content.visualEffect { view, _ in
                    view.distortionEffect(ShaderLibrary.heatHaze(.float(time), .float(a)), maxSampleOffset: CGSize(width: 6, height: 0))
                }
            }
        }
    }
}

extension View {
    func holoShader(strength: Double, tilt: CGPoint) -> some View { modifier(HoloShader(strength: strength, tilt: tilt)) }
    func shockwave(trigger: Int, origin: UnitPoint = .center, amplitude: Double = 16) -> some View {
        modifier(ShockwaveEffect(trigger: trigger, origin: origin, amplitude: amplitude))
    }
    func heatHaze(_ amount: Double = 2.5) -> some View { modifier(HeatHaze(amount: amount)) }
}
