import SwiftUI

@main
struct MoneyApp: App {
    @State private var store = MoneyStore.launch()
    @State private var router = AppRouter()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .tint(Palette.violetText)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                store.save()
            }
        }
    }
}
