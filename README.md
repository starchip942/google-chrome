# Google Chrome

A lightweight Chrome-style browser for iPhone and iPad (iOS 17 or later), written in SwiftUI
with no dependencies. For personal use. On the Home Screen it is called Google Chrome; the Xcode
project/product name is `GoogleChrome` and the bundle ID is `com.starchip942.GoogleChrome`.

- Google start page, address bar, tabs, and an iPad tab strip
- Trending searches from Google Trends in the address bar
- No web history list, search history, accounts, sync or extensions. Open tabs (their addresses
  and which one is selected) are saved and loaded again after a restart or force close; closing a
  tab removes it from that saved set. Copies of visited pages are cleared when the app opens and
  closes. Cookies and other website data are kept so sites can stay signed in, and those can show
  which sites were used.

## Run it

**With a Mac:** open `GoogleChrome.xcodeproj` in Xcode 16.3 or later, choose your team under
Signing & Capabilities, pick your device and press Run.

**Without a Mac:** GitHub Actions builds the app and sends it to TestFlight, signed with your paid
Apple Developer account.

1. Add the four repository secrets listed in `.github/workflows/testflight.yml`.
2. Open Actions > TestFlight > Run workflow.
3. Add yourself as an internal tester in App Store Connect and install from the TestFlight app.
   Each build works for 90 days.

The **Build** workflow only makes an unsigned `.ipa`, without needing any secrets.

## Settings

Tap `...` in the toolbar. Each row switches to its other name when tapped:

- **Browser**: Google (default) or TOR. Choosing TOR starts recording; choosing Google stops and saves.
  **Choosing TOR does not route anything through Tor.**
- **Signature Style**: X (default) or O. X records with the back camera, O with the front camera.
  Changing it while recording saves the current clip and continues with the other camera.
- **API**: Vulkan (default) or Java. Vulkan records video + audio; Java records audio only.
  Changing it while recording saves the current clip and continues with the other mode.
- **Sensitivity**: Low (default) or High. Only changes how Photo mode fits the photo on screen.
- Below these are ordinary-looking Chrome settings (Search engine, Theme, Safe Browsing, etc.).
  They only remember the shown choice and do nothing else.
- **Photo mode** (bottom row): opens the photo picker. The chosen photo fills the screen on black
  without cropping and recording starts at the best quality with the front camera. A long swipe
  **down** (finger moving down) plays one haptic, then after 5 seconds saves and closes the photo,
  closes Settings and returns to Google. A long swipe **up** (finger moving up) plays one haptic,
  then after 5 seconds drops the current take and opens the photo picker for another photo.
  Cancelling that picker keeps the photo and records it again.
- **Sensitivity** (directly under Photo mode): `Low` (default) shows the photo at its own
  proportions with black filling the rest; `High` zooms the photo until it fills the whole screen.

Front-camera quality note: the front TrueDepth camera on iPad Pro M5 tops out at 1080p video
(Apple spec), so Photo mode picks the best format that camera actually exposes — 1080p60 there.
Cameras that expose 4K formats (for example iPhone 11) still get 4K60, else the highest 4K frame
rate available (normally 4K30).

Video is 4K at 60 fps when the camera offers it. Otherwise highest quality wins: 4K (at its
highest available frame rate, normally 30 fps), then the largest non-4K video format, with 60 fps
preferred over 30 fps only among formats of the same size. Audio is included when microphone
access is allowed. The flashlight/torch is forced off once while the camera is configured and is
never turned on.

- A fresh launch (opening the app from a closed state) always starts recording and shows
  **Browser** as TOR.
- Switching to another app stops and saves an active recording and puts **Browser** back on
  Google. Coming back to the already running app leaves it on Google and never starts recording
  by itself; choose TOR again for the next session.
- Finished video goes to Photos. If Photos access is not allowed, video stays in
  `Documents/Recordings`. Audio-only clips always stay in `Documents/Recordings`. Both are visible
  in the Files app under On My iPhone/iPad > Google Chrome > Recordings. Photo mode clips save the
  same way as video.
- Nothing on screen changes while recording.

The recorder lives in `GoogleChrome/RecorderController.swift`; `GoogleChrome/AppSettings.swift`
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
