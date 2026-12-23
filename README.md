# RadarBrowser

A lightweight Chrome-style browser for iPhone and iPad (iOS 17 or later), written in SwiftUI
with no dependencies. For personal use. On the Home Screen it is called Google Chrome.

- Google start page, address bar, tabs, and an iPad tab strip
- Trending searches from Google Trends in the address bar
- No web history, search history, accounts, sync or extensions. Tabs are gone after a restart.
  Copies of visited pages are cleared when the app opens and closes. Cookies and other website
  data are kept so sites can stay signed in, and those can show which sites were used.

## Run it

**With a Mac:** open `RadarBrowser.xcodeproj` in Xcode 16.3 or later, choose your team under
Signing & Capabilities, pick your device and press Run.

**Without a Mac:** on GitHub, open Actions > Build > Run workflow. Download the
`RadarBrowser-unsigned` file from the finished run, unzip it, and install the `.ipa` with a tool
that signs it with your Apple ID, such as Sideloadly. With a free Apple ID it has to be signed
again every 7 days.

## Settings

Tap `...` in the toolbar. Each row switches to its other name when tapped:

- **Browser**: Google (default) or TOR
- **Signature Style**: O (default) or X

These only remember the selected name. **Choosing TOR does not route anything through Tor.**
`RadarBrowser/AppSettings.swift` is the place to start adding behavior.

## Keyboard shortcuts

| Keys | Action |
| --- | --- |
| ⌘T or ⌘N / ⌘W | New tab / close tab |
| ⌘L | Address bar |
| ⌘R / ⌘. | Reload / stop |
| ⌘[ / ⌘] | Back / forward |
| ⇧⌘[ / ⇧⌘], ⌃⇧Tab / ⌃Tab, ⌥⌘← / ⌥⌘→ | Previous / next tab |
| ⌘1 to ⌘8, ⌘9 | Go to that tab, last tab |
| ⇧⌘\ | Show all tabs |
| ⌘, | Settings |
| ↑ ↓ Return Esc | Pick a suggestion, open it, cancel |
| ⌘-click | Open a link in a background tab (iOS 18.4 or later) |
