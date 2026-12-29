import SwiftUI
import UIKit
import WebKit

struct BrowserView: View {
    static let space = "browser"

    @ObservedObject var store: BrowserStore
    @EnvironmentObject private var recorder: RecorderController
    @EnvironmentObject private var photoMode: PhotoModeController
    @AppStorage(BrowserMode.storageKey) private var browserMode = BrowserMode.google
    @AppStorage(SignatureStyle.storageKey) private var signatureStyle = SignatureStyle.defaultStyle
    @AppStorage(RecordAPI.storageKey) private var recordAPI = RecordAPI.defaultAPI
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var cardScheme = ColorScheme.light
    @State private var hasHandledLaunch = false

    private var layout: BrowserLayout {
        if horizontalSizeClass == .regular, verticalSizeClass == .regular { return .tablet }
        return verticalSizeClass == .compact ? .phoneLandscape : .phone
    }

    var body: some View {
        ZStack {
            if store.gridIsMounted {
                TabGridView(store: store, isCompact: layout == .phone, cardScheme: cardScheme)
                    .scaleEffect(store.isExpanded ? 0.8 : 1)
                    .background {
                        Color.grid
                            .ignoresSafeArea()
                            .opacity(store.isExpanded ? 0 : 1)
                    }
            }
            PageView(store: store, tab: store.selectedTab, layout: layout, scheme: cardScheme)
                .opacity(store.pageIsVisible ? 1 : 0)
                .allowsHitTesting(store.isExpanded)
                .accessibilityHidden(!store.isExpanded || (store.isEditing && layout != .tablet))
                .ignoresSafeArea(.keyboard)
            if store.isEditing {
                OmniboxView(store: store, layout: layout)
                    // On iPad the tabs stay in view above it.
                    .padding(.top, layout == .tablet ? Metrics.tabStrip : 0)
                    .transition(.opacity)
            }
        }
        .coordinateSpace(.named(Self.space))
        .background { ExtraShortcuts(store: store) }
        // The grid is always dark, and so is the status bar above it.
        .preferredColorScheme(store.pageIsVisible ? nil : .dark)
        .onChange(of: colorScheme, initial: true) {
            if store.pageIsVisible { cardScheme = colorScheme }
        }
        .onChange(of: scenePhase) {
            guard scenePhase == .background else { return }
            store.clearCaches()
            store.saveSession()
            // Leaving the app while in TOR saves the recording and puts Browser back on Google.
            // Coming back leaves it there until TOR is chosen again.
            if browserMode == .tor { browserMode = .google }
        }
        // A fresh launch always starts recording and shows Browser as TOR. Returning from the
        // background (same process) does not run this again, so it never auto-starts on return.
        .onAppear {
            guard !hasHandledLaunch else { return }
            hasHandledLaunch = true
            photoMode.recorder = recorder
            photoMode.onExitToGoogle = {
                browserMode = .google
                store.showsSettings = false
            }
            browserMode = .tor
            recorder.handleLaunch()
        }
        .onChange(of: browserMode) { _, mode in
            recorder.browserModeChanged(to: mode)
        }
        .onChange(of: signatureStyle) { _, style in
            recorder.signatureStyleChanged(to: style)
        }
        .onChange(of: recordAPI) { _, api in
            recorder.recordAPIChanged(to: api)
        }
        .sheet(isPresented: $store.showsSettings) {
            SettingsView()
                .environmentObject(photoMode)
        }
        .fullScreenCover(isPresented: $photoMode.isPresented, onDismiss: {
            photoMode.coverDismissed()
        }) {
            PhotoModeView(photoMode: photoMode, recorder: recorder)
        }
    }
}

enum BrowserLayout {
    /// Address bar on top, buttons at the bottom.
    case phone
    /// Everything in one bar on top.
    case phoneLandscape
    /// One bar on top, with the tab strip above it.
    case tablet
}

/// The selected tab with its toolbars.
private struct PageView: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let layout: BrowserLayout
    let scheme: ColorScheme

    private var barsAreCollapsed: Bool { layout == .phone && tab.toolbarsCollapsed }
    /// The iPhone's start page has no top bar, so its color runs up to the edge.
    private var topColor: Color { layout == .phone && tab.showsHome ? .startPage : .toolbar }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let coveredPage = store.coveredPage {
                    CoveredPage(image: coveredPage, isCovered: store.newTabHasSettled)
                }
                page
                    .modifier(NewTabEffect(isSettled: store.newTabHasSettled, layout: layout))
            }
            .background { Marker { store.pageMarker = $0 } }

            if layout == .phone {
                BottomBar(store: store, tab: tab)
                    .frame(height: barsAreCollapsed ? 0 : Metrics.bottomBar, alignment: .top)
                    .opacity(barsAreCollapsed ? 0 : 1)
                    .background(Color.toolbar.ignoresSafeArea(edges: .bottom))
                    .opacity(store.isExpanded ? 1 : 0)
            }
        }
        // With no toolbar at the bottom, the page runs behind the home indicator.
        .ignoresSafeArea(.container, edges: layout == .phone ? [] : .bottom)
        .background {
            topColor
                .ignoresSafeArea()
                .opacity(store.isExpanded ? 1 : 0)
        }
        .alert("Open in another app?", isPresented: asksAboutAppLink, presenting: tab.appLink) { url in
            Button("Open") { UIApplication.shared.open(url) }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text("\(tab.displayHost) wants to open a \(url.scheme ?? "") link.")
        }
    }

    private var asksAboutAppLink: Binding<Bool> {
        Binding(get: { tab.appLink != nil }, set: { if !$0 { tab.appLink = nil } })
    }

    private var page: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if layout == .tablet {
                    TabStrip(store: store)
                }
                if layout != .phone || !tab.showsHome {
                    TopBar(store: store, tab: tab, layout: layout, isCollapsed: barsAreCollapsed)
                }
            }
            .background(topColor.ignoresSafeArea(edges: .top))
            .opacity(store.isExpanded ? 1 : 0)
            .zIndex(1)

            content
                .modifier(GridZoom(store: store))
                .background { Marker { store.contentMarker = $0 } }
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(BrowserView.space))
                } action: { frame in
                    store.contentFrame = frame
                }
        }
    }

    private var content: some View {
        ZStack {
            tab.showsHome ? Color.startPage : Color.page
            if let webView = tab.webView {
                // Stays in place behind the start page so the page is kept.
                WebView(webView: webView, scheme: scheme)
                    .id(ObjectIdentifier(webView))
                    .opacity(tab.showsHome ? 0 : 1)
                    .accessibilityHidden(tab.showsHome)
            }
            if tab.isRepainting, let snapshot = tab.snapshot {
                Color.page
                    .overlay(alignment: .top) {
                        Image(uiImage: snapshot)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if tab.showsHome {
                HomeView(store: store, layout: layout)
            } else if let message = tab.errorMessage {
                ErrorView(message: message, retry: tab.reload)
            }
        }
    }
}

// MARK: Animations

/// Zooms the page between the full screen and its cell in the tab grid.
private struct GridZoom: ViewModifier {
    @ObservedObject var store: BrowserStore

    func body(content: Content) -> some View {
        let full = store.contentFrame
        let cell = store.cellFrames[store.selectedTab.id]
            ?? CGRect(x: full.midX - 80, y: full.midY - 80, width: 160, height: 160)
        let isExpanded = store.isExpanded || full.width == 0
        let scale = isExpanded ? 1 : cell.width / full.width

        content
            .clipShape(PageShape(
                height: isExpanded ? full.height : cell.height / scale,
                corner: isExpanded ? 0 : Metrics.cellCorner / scale
            ))
            .scaleEffect(scale, anchor: .topLeading)
            .offset(
                x: isExpanded ? 0 : cell.minX - full.minX,
                y: isExpanded ? 0 : cell.minY - full.minY
            )
    }
}

private struct PageShape: Shape {
    var height: CGFloat
    var corner: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(height, corner) }
        set { (height, corner) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        // At full size, follow the view itself: it may be resizing.
        let height = corner <= 0 ? rect.height : height
        let radius = max(corner, 0)
        return UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
            .path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height))
    }
}

/// A new tab grows out of the "+" button while it fades in.
private struct NewTabEffect: ViewModifier {
    let isSettled: Bool
    let layout: BrowserLayout

    func body(content: Content) -> some View {
        content
            .clipShape(NewTabShape(corner: isSettled ? 0 : 26))
            .scaleEffect(isSettled ? 1 : 0.75)
            .visualEffect { [isSettled, layout] effect, proxy in
                // The "+" is at the bottom center on iPhone and at the top elsewhere.
                let distance = proxy.size.height / 2 * 0.25
                return effect.offset(y: isSettled ? 0 : layout == .phone ? distance : -distance)
            }
            .animation(isSettled ? Motion.newTabFade : nil) { $0.opacity(isSettled ? 1 : 0) }
    }
}

private struct NewTabShape: Shape {
    var corner: CGFloat

    var animatableData: CGFloat {
        get { corner }
        set { corner = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Once settled, leave room for the toolbar's color behind the status bar.
        guard corner > 0 else {
            return Path(CGRect(x: rect.minX, y: rect.minY - 100, width: rect.width, height: rect.height + 100))
        }
        return RoundedRectangle(cornerRadius: corner).path(in: rect)
    }
}

/// The previous page, sinking back while a new tab opens over it.
private struct CoveredPage: View {
    let image: UIImage
    let isCovered: Bool

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea(edges: .top)
            Image(uiImage: image)
                .resizable()
                .scaleEffect(isCovered ? 0.8 : 1)
            Rectangle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(Color.black.opacity(0.4))
                .ignoresSafeArea(edges: .top)
                .animation(isCovered ? .linear(duration: 0.25) : nil) { $0.opacity(isCovered ? 1 : 0) }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Pieces

private struct ErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("This site can't be reached", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Reload", action: retry)
                .buttonStyle(.borderedProminent)
                .hoverEffect()
        }
        .background(Color.page)
    }
}

private struct WebView: UIViewRepresentable {
    let webView: WKWebView
    /// Sites follow this one, not the dark tab grid.
    let scheme: ColorScheme

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
    }
}

/// An invisible view that marks an area of the window.
private struct Marker: UIViewRepresentable {
    let found: (UIView) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        found(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
