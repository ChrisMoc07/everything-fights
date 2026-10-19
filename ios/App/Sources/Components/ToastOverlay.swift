import SwiftUI
import EverythingFightsKit

/// Toasts drop in from the top, one at a time.
struct ToastOverlay: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let t = model.toasts.first {
                HStack(spacing: 12) {
                    Image(systemName: t.symbol)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(t.color)
                        .frame(width: 40, height: 40)
                        .background(t.color.opacity(0.18), in: Circle())
                        .symbolEffect(.bounce, value: t.id)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.system(.subheadline, design: .rounded).weight(.heavy))
                        if let d = t.detail { Text(d).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(2) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .glassCard(cornerRadius: 20, tint: t.color)
                .underglow(t.color, radius: 16, opacity: 0.35, period: 2)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(t.id)
                .onTapGesture { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { model.dismissToast(t.id) } }
                .task(id: t.id) {
                    try? await Task.sleep(nanoseconds: 2_800_000_000)
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { model.dismissToast(t.id) }
                }
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.75), value: model.toasts.first?.id)
    }
}
