import SwiftUI
import UIKit

extension Color {
    static let page = Color(light: 0xFFFFFF, dark: 0x202124)
    static let field = Color(light: 0xF1F3F4, dark: 0x3C4043)
    static let icon = Color(light: 0x5F6368, dark: 0xE8EAED)
    static let tabStrip = Color(light: 0xDEE1E6, dark: 0x000000)
    static let grid = Color(light: 0x202124, dark: 0x000000)
    static let gridCell = Color(light: 0x3C4043, dark: 0x3C4043)

    private init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat(hex >> 16 & 0xFF) / 255,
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
    static let topBar: CGFloat = 54
    static let topBarCollapsed: CGFloat = 32
    static let topBarWide: CGFloat = 62
    static let locationBar: CGFloat = 46
    static let locationBarWide: CGFloat = 42
    static let locationBarMaxWidth: CGFloat = 600
    static let bottomBar: CGFloat = 48
    static let cellCorner: CGFloat = 20
    static let cellHeader: CGFloat = 32
}
