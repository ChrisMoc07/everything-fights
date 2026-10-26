import PhotosUI
import SwiftUI
import EverythingFightsKit

struct ScanView: View {
    @Environment(AppModel.self) private var model
    @State private var showCamera = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var working = false
    @State private var revealed: PersonalCard?
    @State private var revealIsNew = false
    @State private var message: String?
    @State private var inboxOpen = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    statusChips
                    if let daily = model.daily { DailyRewardCard(status: daily) }
                    scanner
                    buttons
                    if let message {
                        Text(message)
                            .font(.callout)
                            .multilineTextAlignment(.center)
                            .padding(16)
                            .frame(maxWidth: .infinity)
                            .glassCard(cornerRadius: 18)
                            .transition(.scale(scale: 0.95).combined(with: .opacity))
                    }
                    QuestList(quests: model.quests, compact: true)
                    mostWanted
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: message)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Everything Fights")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { InboxButton(open: $inboxOpen) } }
            .sheet(isPresented: $inboxOpen) { InboxView() }
            .onChange(of: model.deepLink) { _, link in
                if link == .inbox { inboxOpen = true; model.deepLink = nil }
            }
            .refreshable { await model.refreshAll() }
            .sheet(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    if let image { Task { await process(image) } }
                }
                .ignoresSafeArea()
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await process(image)
                    }
                    pickerItem = nil
                }
            }
            .onAppear {
                if model.route.inbox { inboxOpen = true }
                if let id = model.route.reveal, revealed == nil, let card = model.state.cards.last(where: { $0.typeID == id }) {
                    revealIsNew = true
                    revealed = card
                }
            }
            .fullScreenCover(item: $revealed) { card in
                RevealView(card: card, isNewType: revealIsNew)
            }
        }
    }

    private var statusChips: some View {
        HStack(spacing: 8) {
            Pill(text: "\(model.scanStreak) day\(model.scanStreak == 1 ? "" : "s")", symbol: "flame.fill",
                 color: model.scanStreak > 0 ? Color(hex: "#FF8A3D") : Theme.textSecondary)
            Pill(text: "Lv \(model.level.level)", symbol: "star.circle.fill", color: Color(hex: "#E8A400"))
            Spacer()
            ScanPips(left: model.scansLeftToday, total: model.state.allowance.perDay)
        }
    }

    private var scanner: some View {
        VStack(spacing: 14) {
            ScannerRing(working: working)
                .frame(width: 230, height: 230)
                .overlay {
                    VStack(spacing: 8) {
                        if working {
                            Text("Identifying…").font(.system(.headline, design: .rounded).weight(.heavy))
                        } else {
                            Image(systemName: "camera.viewfinder")
                                .font(.system(size: 52, weight: .light))
                                .foregroundStyle(Theme.accentGradient)
                                .symbolEffect(.pulse)
                            Text("Point at anything").font(.system(.headline, design: .rounded).weight(.heavy))
                        }
                    }
                }
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                Text("Today's theme:").foregroundStyle(Theme.textSecondary)
                Text(model.todaysTheme.name).fontWeight(.bold)
            }
            .font(.system(.subheadline, design: .rounded))
        }
        .padding(.vertical, 8)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.shared.tap(0.5)
                showCamera = true
            } label: {
                Label("Scan", systemImage: "camera.fill")
            }
            .buttonStyle(GlowButtonStyle())
            .disabled(working || !UIImagePickerController.isSourceTypeAvailable(.camera))

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Photo", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(GlassCapsuleStyle())
            .frame(maxWidth: 140)
            .disabled(working)
        }
    }

    @ViewBuilder private var mostWanted: some View {
        let wanted = model.book.mostWanted(limit: 3)
        if !wanted.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Still out there")
                ForEach(wanted) { t in
                    let c = Theme.tierColor(t.tier, model.catalog)
                    HStack(spacing: 12) {
                        Image(systemName: model.catalog.info(t.tier).symbol)
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(c)
                            .frame(width: 38, height: 38)
                            .background(c.opacity(0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .shadow(color: c.opacity(0.7), radius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("A \(t.tier.displayName.lowercased()) fighter").font(.system(.subheadline, design: .rounded).weight(.bold))
                            Text("Somewhere in \(model.catalog.sets.first { $0.id == t.set }?.name ?? t.set)")
                                .font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text("???").font(.system(.headline, design: .rounded).weight(.black)).foregroundStyle(c.opacity(0.8))
                    }
                    .padding(12)
                    .glassCard(cornerRadius: 18, tint: c)
                }
            }
        }
    }

    private func process(_ image: UIImage) async {
        working = true
        message = nil
        let result = await model.scan(image)
        working = false
        switch result {
        case let .card(card, isNew):
            revealIsNew = isNew
            revealed = card
        case let .unknown(top):
            Haptics.shared.warning()
            message = top.isEmpty
                ? "Couldn't make out an object. Try better light, closer up."
                : "That's not in the catalog yet. It looked like: \(top.joined(separator: ", "))."
        case let .refused(reason):
            Haptics.shared.warning()
            message = reason
        case .outOfScans:
            Haptics.shared.warning()
            message = "No scans left today. Come back tomorrow."
        }
    }
}
