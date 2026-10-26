import SwiftUI

// The card you tap grows into the screen it opens (iOS 18 zoom transition), and shrinks back
// on the way out. Older systems get the normal push. Rule 16.
extension View {
    @ViewBuilder func zoomSource(_ id: some Hashable, in ns: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { matchedTransitionSource(id: id, in: ns) } else { self }
    }

    @ViewBuilder func zoomDestination(_ id: some Hashable, in ns: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: ns)) } else { self }
    }
}
