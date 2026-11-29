import SwiftUI
import TipKit

@main
struct MoneyApp: App {
    @State private var store = MoneyStore.shared
    @State private var router = AppRouter()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        try? Tips.configure([.displayFrequency(.immediate)])
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .tint(Palette.violetText)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // A new day means a new daily number.
                store.now = .now
            default:
                store.save()
            }
        }
    }
}
