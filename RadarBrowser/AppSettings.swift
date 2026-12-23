import Foundation

// These settings only remember which name is selected. Nothing else in the app
// reads them yet, so switching them has no effect on browsing.
//
// To hook up behavior, read the value anywhere in SwiftUI with:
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

    var next: SignatureStyle { self == .o ? .x : .o }
}
