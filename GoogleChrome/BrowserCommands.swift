import SwiftUI

/// Keyboard shortcuts for the Magic Keyboard. Hold Command to see the list.
struct BrowserCommands: Commands {
    @ObservedObject var store: BrowserStore

    private var isAwayFromPage: Bool { store.showsSettings || store.gridIsMounted }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { store.newTab(startEditing: true) }
                .keyboardShortcut("t")
                .disabled(store.showsSettings)
            Button("Open Location") { store.startEditing() }
                .keyboardShortcut("l")
                .disabled(isAwayFromPage)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") { store.close(store.selectedTab) }
                .keyboardShortcut("w")
                .disabled(store.showsSettings)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings") { store.showsSettings = true }
                .keyboardShortcut(",")
        }
        CommandMenu("Page") {
            Button("Reload") { store.selectedTab.reload() }
                .keyboardShortcut("r")
                .disabled(isAwayFromPage)
            Button("Stop") { store.selectedTab.stop() }
                .keyboardShortcut(".")
                .disabled(isAwayFromPage)
            Button("Back") { store.selectedTab.goBack() }
                .keyboardShortcut("[")
                .disabled(isAwayFromPage)
            Button("Forward") { store.selectedTab.goForward() }
                .keyboardShortcut("]")
                .disabled(isAwayFromPage)
        }
        CommandMenu("Tabs") {
            Button("Show All Tabs") { store.toggleGrid() }
                .keyboardShortcut("\\", modifiers: [.command, .shift])
                .disabled(store.showsSettings)
            Button("Next Tab") { store.selectTab(offsetBy: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(store.showsSettings)
            Button("Previous Tab") { store.selectTab(offsetBy: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(store.showsSettings)
            ForEach(1..<10) { number in
                Button(number == 9 ? "Last Tab" : "Tab \(number)") {
                    store.selectTab(number: number)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(number))))
                .disabled(store.showsSettings)
            }
        }
    }
}

/// Chrome's other shortcuts for the same actions. A menu item can only have one.
struct ExtraShortcuts: View {
    let store: BrowserStore

    var body: some View {
        Group {
            Button("Next Tab") { store.selectTab(offsetBy: 1) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Tab") { store.selectTab(offsetBy: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("Next Tab") { store.selectTab(offsetBy: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Previous Tab") { store.selectTab(offsetBy: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("New Tab") { store.newTab(startEditing: true) }
                .keyboardShortcut("n")
        }
        .disabled(store.showsSettings)
        .opacity(0)
        .accessibilityHidden(true)
    }
}
