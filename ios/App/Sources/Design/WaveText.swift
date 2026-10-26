import SwiftUI
import EverythingFightsKit

/// Big titles that rise in letter by letter ("VICTORY", "NEW DISCOVERY"). iOS 18 draws each
/// glyph itself; older systems and Reduce Motion get a plain fade. Rule 15 in docs/design.md.
struct WaveText: View {
    let text: String
    var font: Font = Theme.display(46)
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.9)) { progress = 1 }
            }
    }

    @ViewBuilder private var content: some View {
        if #available(iOS 18.0, *), !reduceMotion {
            Text(text).font(font).textRenderer(WaveRenderer(progress: progress))
        } else {
            Text(text).font(font).opacity(progress)
        }
    }
}

@available(iOS 18.0, *)
private struct WaveRenderer: TextRenderer {
    var progress: Double
    var lift: Double = 18

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        let glyphs = layout.flatMap { $0 }.flatMap { $0 }
        let n = Double(max(glyphs.count, 1))
        for (i, glyph) in glyphs.enumerated() {
            // each letter starts a little after the last, inside the first 60% of the time
            let start = Double(i) / n * 0.6
            let k = min(max((progress - start) / 0.4, 0), 1)
            // overshoot a bit then settle, like the springs elsewhere
            let ease = 1 - pow(1 - k, 3)
            var c = ctx
            c.opacity = k
            c.translateBy(x: 0, y: (1 - ease) * lift - sin(k * .pi) * 4)
            c.draw(glyph)
        }
    }
}
