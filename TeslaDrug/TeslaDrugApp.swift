import SwiftUI

@main
struct TeslaDrugApp: App {
    @StateObject private var engine = EngineController()
    @StateObject private var remote = RemoteModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .environmentObject(remote)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
