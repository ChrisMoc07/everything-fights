import SwiftUI

/// A little banner that drops in from the top: level ups, quests, alerts.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let detail: String?
    let symbol: String
    let color: Color
}
