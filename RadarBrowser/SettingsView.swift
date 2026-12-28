import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var recorder: RecorderController
    @AppStorage(BrowserMode.storageKey) private var browserMode = BrowserMode.google
    @AppStorage(SignatureStyle.storageKey) private var signatureStyle = SignatureStyle.defaultStyle

    var body: some View {
        NavigationStack {
            Form {
                SwitchRow(title: "Browser", value: browserMode.rawValue) {
                    browserMode = browserMode.next
                }
                SwitchRow(title: "Signature Style", value: signatureStyle.rawValue) {
                    signatureStyle = signatureStyle.next
                }
                // After the app was in the background recording is stopped, so it can be started again here.
                SwitchRow(title: "Recorder", value: recorder.isRecording ? "Stop" : "Start") {
                    recorder.toggleManualRecording()
                }
                if let error = recorder.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
