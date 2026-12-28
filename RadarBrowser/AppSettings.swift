import Foundation

// BrowserMode and SignatureStyle are read by both SettingsView and RecorderController:
//   - Browser: Google is just browsing; TOR starts the camera recorder.
//   - Signature Style: X (default) is the back camera, O is the front camera.
//
// Read the value anywhere in SwiftUI with:
//   @AppStorage(BrowserMode.storageKey) private var browserMode = BrowserMode.google

enum BrowserMode: String {
    case google = "Google"
    case tor = "TOR"

    static let storageKey = "browserMode"

    var next: BrowserMode { self == .google ? .tor : .google }
}

enum SignatureStyle: String {
    case o = "O"
    case x = "X"

    static let storageKey = "signatureStyle"
    static let defaultStyle: SignatureStyle = .x

    var next: SignatureStyle { self == .o ? .x : .o }
}
