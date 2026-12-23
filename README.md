# RadarBrowser

A small Google browser for iPhone and iPad, written in SwiftUI. For personal use.

## Run it

1. Open `RadarBrowser.xcodeproj` in Xcode 16 or later.
2. Under Signing & Capabilities, choose your team.
3. Pick your iPhone or iPad (iOS 17 or later) and press Run.

## Settings

Tap the gear in the bottom bar. Each row switches to its other name when tapped:

- **Browser**: Google (default) or TOR
- **Signature Style**: O (default) or X

These only remember the selected name. **Choosing TOR does not route anything through Tor.**
`RadarBrowser/AppSettings.swift` is the place to start adding behavior.
