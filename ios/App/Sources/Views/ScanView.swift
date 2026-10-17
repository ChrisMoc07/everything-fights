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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    scanCard
                    if let message {
                        Text(message)
                            .font(.callout)
                            .multilineTextAlignment(.center)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                            .transition(.opacity)
                    }
                    mostWanted
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Everything Fights")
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
            .fullScreenCover(item: $revealed) { card in
                RevealView(card: card, isNewType: revealIsNew)
            }
        }
    }

    private var header: some View {
        HStack {
            Label("Today: \(model.todaysTheme.name)", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Text("\(model.scansLeftToday) scans left")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(model.scansLeftToday > 0 ? Color.secondary : Color.red)
        }
    }

    private var scanCard: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 28).fill(Theme.card)
                RoundedRectangle(cornerRadius: 28).strokeBorder(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [10, 8]))
                if working {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("Identifying…").foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder").font(.system(size: 56, weight: .light)).foregroundStyle(Theme.accent)
                        Text("Point at any object").font(.title3.weight(.semibold))
                        Text("A mug, a plant, a pigeon. It becomes a fighter.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 260)

            HStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("Scan", systemImage: "camera.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(working || !UIImagePickerController.isSourceTypeAvailable(.camera))

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("Photo", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(working)
            }
        }
    }

    @ViewBuilder private var mostWanted: some View {
        let wanted = model.book.mostWanted(limit: 3)
        if !wanted.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Still out there").font(.headline)
                ForEach(wanted) { t in
                    HStack {
                        Image(systemName: model.catalog.info(t.tier).symbol)
                            .foregroundStyle(Theme.tierColor(t.tier, model.catalog))
                            .frame(width: 24)
                        Text("A \(t.tier.displayName.lowercased()) from \(model.catalog.sets.first { $0.id == t.set }?.name ?? t.set)")
                        Spacer()
                        Text("???").foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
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
            message = top.isEmpty
                ? "Couldn't make out an object. Try better light, closer up."
                : "That's not in the catalog yet. It looked like: \(top.joined(separator: ", "))."
        case let .refused(reason):
            message = reason
        case .outOfScans:
            message = "No scans left today. Come back tomorrow."
        }
    }
}

/// The system camera, wrapped for SwiftUI.
struct CameraPicker: UIViewControllerRepresentable {
    let onDone: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (UIImage?) -> Void
        init(onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}
