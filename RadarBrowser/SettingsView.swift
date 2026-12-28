import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BrowserMode.storageKey) private var browserMode = BrowserMode.google
    @AppStorage(SignatureStyle.storageKey) private var signatureStyle = SignatureStyle.defaultStyle
    @AppStorage(RecordAPI.storageKey) private var recordAPI = RecordAPI.defaultAPI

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
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A row that shows the current choice and switches to the other one when tapped.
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
