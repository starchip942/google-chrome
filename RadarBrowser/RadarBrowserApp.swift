import SwiftUI

@main
struct RadarBrowserApp: App {
    @StateObject private var store = BrowserStore()

    var body: some Scene {
        WindowGroup {
            BrowserView(store: store)
        }
        .commands {
            BrowserCommands(store: store)
        }
    }
}
