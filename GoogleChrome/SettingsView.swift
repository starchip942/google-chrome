import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var photoMode: PhotoModeController
    @EnvironmentObject private var recorder: RecorderController
    @AppStorage(BrowserMode.storageKey) private var browserMode = BrowserMode.google
    @AppStorage(SignatureStyle.storageKey) private var signatureStyle = SignatureStyle.defaultStyle
    @AppStorage(RecordAPI.storageKey) private var recordAPI = RecordAPI.defaultAPI
    @AppStorage(PhotoSensitivity.storageKey) private var photoSensitivity = PhotoSensitivity.defaultSensitivity

    var body: some View {
        NavigationStack {
            Form {
                SwitchRow(title: "Browser", value: browserMode.rawValue) {
                    browserMode = browserMode.next
                }
                SwitchRow(title: "Signature Style", value: signatureStyle.rawValue) {
                    signatureStyle = signatureStyle.next
                }
                SwitchRow(title: "API", value: recordAPI.rawValue) {
                    recordAPI = recordAPI.next
                }

                // Ordinary-looking Chrome settings. They only remember the shown name and
                // change nothing else in the app.
                PlaceholderSetting(title: "Search engine", choices: ["Google", "Bing", "DuckDuckGo"], key: "placeholder.searchEngine")
                PlaceholderSetting(title: "Theme", choices: ["System", "Light", "Dark"], key: "placeholder.theme")
                PlaceholderSetting(title: "Safe Browsing", choices: ["Standard", "Enhanced"], key: "placeholder.safeBrowsing")
                PlaceholderSetting(title: "Preload pages", choices: ["Standard", "Extended"], key: "placeholder.preload")
                PlaceholderSetting(title: "Google Password Manager", choices: ["On", "Off"], key: "placeholder.passwords")
                PlaceholderSetting(title: "Autofill and payments", choices: ["On", "Off"], key: "placeholder.autofill")
                PlaceholderSetting(title: "Translate", choices: ["On", "Off"], key: "placeholder.translate")
                PlaceholderSetting(title: "Do Not Track", choices: ["Off", "On"], key: "placeholder.doNotTrack")
                PlaceholderSetting(title: "Notifications", choices: ["Ask first", "Allowed"], key: "placeholder.notifications")
                PlaceholderSetting(title: "Homepage", choices: ["New Tab", "Google"], key: "placeholder.homepage")
                SwitchRow(title: "Photo mode", value: "Select") {
                    photoMode.pickPhoto()
                }
                SwitchRow(title: "Sensitivity", value: photoSensitivity.rawValue) {
                    photoSensitivity = photoSensitivity.next
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(photoMode.isChoosingPhoto)
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Keep the sheet around while a photo is being loaded or shown so the cover always has
        // a host to present from.
        .interactiveDismissDisabled(photoMode.isChoosingPhoto || photoMode.isPresented)
        // Presented from the sheet so the photo covers Settings and the browser together.
        .fullScreenCover(isPresented: $photoMode.isPresented, onDismiss: {
            photoMode.coverDismissed()
        }) {
            PhotoModeView(photoMode: photoMode, recorder: recorder)
        }
    }
}

/// A row that shows the current choice and switches to the next one when tapped.
private struct SwitchRow: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                Text(value).foregroundStyle(Color.accentColor)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A row that cycles through real-sounding Chrome choices and has no effect on anything.
private struct PlaceholderSetting: View {
    let title: String
    let choices: [String]
    @AppStorage private var choice: String

    init(title: String, choices: [String], key: String) {
        self.title = title
        self.choices = choices
        _choice = AppStorage(wrappedValue: choices[0], key)
    }

    var body: some View {
        SwitchRow(title: title, value: choice) {
            let index = choices.firstIndex(of: choice) ?? 0
            choice = choices[(index + 1) % choices.count]
        }
    }
}
