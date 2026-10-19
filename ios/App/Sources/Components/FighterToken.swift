import SwiftUI
import EverythingFightsKit

/// Round fighter icon for battles and team pickers.
struct FighterToken: View {
    let type: FighterType
    let catalog: Catalog
    var size: CGFloat = 64
    var photo: UIImage?

    var body: some View {
        ZStack {
            Circle().fill(Theme.elementGradient(type.element))
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().clipShape(Circle()).padding(3)
            } else {
                Image(systemName: Theme.elementSymbol(type.element))
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(Theme.tierColor(type.tier, catalog), lineWidth: type.tier == .common ? 1 : 2.5))
        .shadow(color: Theme.elementColor(type.element).opacity(0.5), radius: 10)
    }
}
