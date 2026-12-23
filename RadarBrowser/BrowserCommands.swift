import SwiftUI

/// Keyboard shortcuts for the Magic Keyboard. Hold Command to see the list.
struct BrowserCommands: Commands {
    @ObservedObject var store: BrowserStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { store.newTab(startEditing: true) }
                .keyboardShortcut("t")
            Button("Open Location") { store.startEditing() }
                .keyboardShortcut("l")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") { store.close(store.selectedTab) }
                .keyboardShortcut("w")
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings") { store.showsSettings = true }
                .keyboardShortcut(",")
        }
        CommandMenu("Page") {
            Button("Reload") { store.selectedTab.reload() }
                .keyboardShortcut("r")
            Button("Stop") { store.selectedTab.stop() }
                .keyboardShortcut(".")
            Button("Back") { store.selectedTab.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { store.selectedTab.goForward() }
                .keyboardShortcut("]")
        }
        CommandMenu("Tabs") {
            Button("Show All Tabs") { store.toggleGrid() }
                .keyboardShortcut("\\", modifiers: [.command, .shift])
            Button("Next Tab") { store.selectTab(offsetBy: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Previous Tab") { store.selectTab(offsetBy: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
            ForEach(1..<10) { number in
                Button(number == 9 ? "Last Tab" : "Tab \(number)") {
                    store.selectTab(number: number)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(number))))
            }
        }
    }
}
