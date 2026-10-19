import Foundation

/// A color as plain numbers, so design rules can be tested without SwiftUI.
public struct RGB: Sendable, Equatable, Hashable, Codable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
    }

    /// "#RRGGBB"; nil for anything else.
    public init?(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    public var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio, 1...21.
    public func contrast(with other: RGB) -> Double {
        let a = luminance + 0.05, b = other.luminance + 0.05
        return max(a, b) / min(a, b)
    }

    /// Rough distance in 0-255 RGB, to check two colors don't look the same.
    public func distance(to o: RGB) -> Double {
        let dr = (r - o.r) * 255, dg = (g - o.g) * 255, db = (b - o.b) * 255
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    public func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }
    public func lighter(_ t: Double) -> RGB { mix(RGB(1, 1, 1), t) }
    public func darker(_ t: Double) -> RGB { mix(RGB(0, 0, 0), t) }
}
