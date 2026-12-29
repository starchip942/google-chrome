import Foundation

// The settings rows only switch between their two names; RecorderController watches them:
//   - Browser: Google is just browsing; TOR starts the recorder.
//   - Signature Style: X (default) is the back camera, O is the front camera.
//   - API: Vulkan (default) records video + audio; Java records audio only.
//
// Read a value anywhere in SwiftUI with:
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

/// The name shown in the API row. Vulkan records video + audio, Java records audio only.
enum RecordAPI: String {
    case vulkan = "Vulkan"
    case java = "Java"

    static let storageKey = "recordAPI"
    static let defaultAPI: RecordAPI = .vulkan

    var next: RecordAPI { self == .vulkan ? .java : .vulkan }
}

/// Photo mode framing. Low shows the whole photo with black around it (default);
/// High zooms and crops the photo until it fills the screen.
enum PhotoSensitivity: String {
    case low = "Low"
    case high = "High"

    static let storageKey = "photoSensitivity"
    static let defaultSensitivity: PhotoSensitivity = .low

    var next: PhotoSensitivity { self == .low ? .high : .low }
}
