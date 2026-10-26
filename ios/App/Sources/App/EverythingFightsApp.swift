import SwiftUI

@main
struct EverythingFightsApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    @State private var model = AppModel()
    @State private var tilt = TiltSensor()

    init() {
        // rounded, heavy navigation titles everywhere
        let large = UIFont.systemFont(ofSize: 34, weight: .heavy)
        let small = UIFont.systemFont(ofSize: 17, weight: .bold)
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        if let d = large.fontDescriptor.withDesign(.rounded) { nav.largeTitleTextAttributes = [.font: UIFont(descriptor: d, size: 34)] }
        if let d = small.fontDescriptor.withDesign(.rounded) { nav.titleTextAttributes = [.font: UIFont(descriptor: d, size: 17)] }
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(tilt)
                .preferredColorScheme(.dark)
                .fontDesign(.rounded)
                .task {
                    SoundPlayer.shared.prepare()
                    model.listenForPush()
                    await model.refreshAll()
                    await model.refreshNotificationStatus()
                }
        }
    }
}
