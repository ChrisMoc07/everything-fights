import SwiftUI
import EverythingFightsKit

struct RollingNumber: View {
    let value: Int
    var font: Font = .system(.title2, design: .rounded).weight(.heavy)

    var body: some View {
        Text("\(value)")
            .font(font)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(value)))
            .animation(.snappy, value: value)
    }
}
