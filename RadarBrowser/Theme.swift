import SwiftUI
import UIKit

/// Colors taken from Chrome for iOS, for light and dark mode.
extension Color {
    static let startPage = Color(light: 0xEDF4FE, dark: 0x202124)
    static let page = Color(light: 0xFFFFFF, dark: 0x202124)
    static let toolbar = Color(light: 0xFFFFFF, dark: 0x353739)
    static let toolbarLine = Color(light: 0xCCCCCC, dark: 0x050506)
    static let field = Color(light: 0xE8EAED, dark: 0x5F6367)
    static let searchBoxTop = Color(light: 0xCAD3E6, dark: 0x5F6368)
    static let searchBoxBottom = Color(light: 0xD9DFED, dark: 0x5F6368)
    static let icon = Color(light: 0x80868B, dark: 0xE8EAED)
    static let closeIcon = Color(light: 0x5F6367, dark: 0xBDC1C5)
    static let tabStrip = Color(light: 0xDADCE0, dark: 0x202124)
    static let grid = Color(light: 0x000000, dark: 0x000000)
    static let gridBlue = Color(light: 0x669DF6, dark: 0x669DF6)
    static let highlight = Color(light: 0x1A73E8, dark: 0x1A73E8)

    private init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                displayP3Red: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

/// Timings and sizes taken from Chrome for iOS (chromium/src/ios/chrome/browser).
enum Motion {
    static let newTab = Animation.spring(duration: 0.75, bounce: 0.25)
    static let newTabFade = Animation.easeOut(duration: 0.3)
    static let openGrid = Animation.spring(duration: 0.3, bounce: 0)
    static let closeGrid = Animation.spring(duration: 0.5, bounce: 0.2)
    static let editing = Animation.easeInOut(duration: 0.25)
    static let toolbars = Animation.easeInOut(duration: 0.25)
}

enum Metrics {
    static let tabStrip: CGFloat = 44
    static let topBar: CGFloat = 54
    static let topBarCollapsed: CGFloat = 32
    static let topBarWide: CGFloat = 62
    static let locationBar: CGFloat = 46
    static let locationBarWide: CGFloat = 42
    static let locationBarMaxWidth: CGFloat = 600
    static let bottomBar: CGFloat = 44
    static let toolbarIcon: CGFloat = 23
    static let cellCorner: CGFloat = 20
    static let cellHeader: CGFloat = 32
    static let suggestionRow: CGFloat = 58
}
