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

**Without a Mac:** GitHub Actions builds the app, signs it with your paid Apple Developer account
and puts it on a private install page that only works for your own devices.

1. Register your iPhone and iPad under Devices in your Apple Developer account.
2. Add the five repository secrets listed in `.github/workflows/install-link.yml`.
3. Open Actions > Install link > Run workflow.
4. Open the install link in Safari on the device and tap Install. iOS asks you to turn on
   Developer Mode the first time. The signature lasts up to a year; run the workflow again to renew
   it, and after registering another device.

The **Build** workflow only makes an unsigned `.ipa`, without needing any secrets.

## Settings

Tap `...` in the toolbar. Each row switches to its other name when tapped:

- **Browser**: Google (default) or TOR. Choosing TOR starts recording; choosing Google stops and saves.
  **Choosing TOR does not route anything through Tor.**
- **Signature Style**: X (default) or O. X records with the back camera, O with the front camera.
  Changing it while recording saves the current clip and continues with the other camera.
- **API**: Vulkan (default) or Java. Vulkan records video + audio; Java records audio only.
  Changing it while recording saves the current clip and continues with the other mode.
- Below these are ordinary-looking Chrome settings (Search engine, Theme, Safe Browsing, etc.).
  They only remember the shown choice and do nothing else.

Video is 4K at 60 fps when the camera offers it, otherwise 4K at 30 fps, otherwise the best
format available. Audio is included when microphone access is allowed. The flashlight/torch is
forced off once while the camera is configured and is never turned on.

- A fresh launch in TOR mode starts recording automatically.
- Switching to another app stops and saves an active recording and puts **Browser** back on
  Google. Coming back to the app leaves it on Google; choose TOR again for the next session.
- Finished video goes to Photos. If Photos access is not allowed, video stays in
  `Documents/Recordings`. Audio-only clips always stay in `Documents/Recordings`. Both are visible
  in the Files app under On My iPhone/iPad > Google Chrome > Recordings.
- Nothing on screen changes while recording.

The recorder lives in `RadarBrowser/RecorderController.swift`; `RadarBrowser/AppSettings.swift`
holds the setting names.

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
