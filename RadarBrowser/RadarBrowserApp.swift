import SwiftUI

@main
struct RadarBrowserApp: App {
    @StateObject private var store = BrowserStore()
    @StateObject private var recorder = RecorderController()

    var body: some Scene {
        WindowGroup {
            BrowserView(store: store)
                .environmentObject(recorder)
        }
        .commands {
            BrowserCommands(store: store)
        }
    }
}
