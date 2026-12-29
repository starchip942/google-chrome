import SwiftUI

@main
struct GoogleChromeApp: App {
    @StateObject private var store = BrowserStore()
    @StateObject private var recorder = RecorderController()
    @StateObject private var photoMode = PhotoModeController()

    var body: some Scene {
        WindowGroup {
            BrowserView(store: store)
                .environmentObject(recorder)
                .environmentObject(photoMode)
        }
        .commands {
            BrowserCommands(store: store)
        }
    }
}
