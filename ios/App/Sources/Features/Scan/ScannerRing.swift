import PhotosUI
import SwiftUI
import EverythingFightsKit

/// The ring on the Scan tab. Spins faster while it's thinking.
struct ScannerRing: View {
    let working: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let angle = reduceMotion ? 0 : (t * (working ? 220 : 36)).truncatingRemainder(dividingBy: 360)
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(Circle().fill(RadialGradient(colors: [Theme.accent.opacity(0.18), .clear], center: .center, startRadius: 0, endRadius: 120)))
                Circle()
                    .strokeBorder(
                        AngularGradient(colors: [Theme.accent, Theme.accentAlt, Color(hex: "#7C5CFF"), .clear, Theme.accent], center: .center),
                        lineWidth: 5
                    )
                    .rotationEffect(.degrees(angle))
                    .shadow(color: Theme.accent.opacity(0.7), radius: 14)
                Circle()
                    .strokeBorder(.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
                    .padding(16)
                    .rotationEffect(.degrees(-angle * 0.5))
            }
        }
    }
}

/// Today's free scans as a row of dots.
struct ScanPips: View {
    let left: Int
    let total: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i < left ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.12)))
                    .frame(width: 14, height: 6)
                    .shadow(color: i < left ? Theme.accent.opacity(0.6) : .clear, radius: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(left) of \(total) scans left today")
    }
}
