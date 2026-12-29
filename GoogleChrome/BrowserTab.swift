import Combine
import SwiftUI
import UIKit
import WebKit

/// One tab: the start page until something is opened, then a web page.
/// The open tabs' addresses are saved by BrowserStore and loaded again after a restart.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    @Published private(set) var webView: WKWebView?
    @Published private(set) var showsHome = true
    /// The address to show. A page can't change it to another site until that site has loaded.
    @Published private(set) var url: URL?
    @Published private(set) var isSecure = false
    @Published private(set) var pageTitle: String?
    @Published private(set) var icon: UIImage?
    @Published private(set) var isLoading = false
    @Published private(set) var progress = 0.0
    @Published private(set) var errorMessage: String?
    @Published private(set) var toolbarsCollapsed = false
    @Published var snapshot: UIImage?
    /// The page is back on screen but not drawn yet, so its picture stands in for it.
    @Published private(set) var isRepainting = false
    /// A link that wants to open another app, waiting for a yes.
    @Published var appLink: URL?
    @Published private var webCanGoBack = false
    @Published private var webCanGoForward = false

    /// Called when a page wants another tab. The flag says whether to switch to it.
    var openTab: ((BrowserTab, Bool) -> Void)?
    /// Called when a page closes itself.
    var closeTab: ((BrowserTab) -> Void)?

    private var requestedURL: URL?
    private var pendingRestoreURL: URL?
    private var requestedNavigation: WKNavigation?
    private var committedURL: URL?
    private var iconHost: String?
    private var wantsFocus = false
    private var needsReload = false
    private var repaintRound = UUID()
    private var lastCrash = Date.distantPast
    private var scrollAnchor: CGFloat = 0
    private var observers: Set<AnyCancellable> = []

    var canGoBack: Bool { !showsHome }
    var canGoForward: Bool { showsHome ? committedURL != nil : webCanGoForward }

    var title: String {
        if showsHome { return "New Tab" }
        if errorMessage == nil, let pageTitle, !pageTitle.isEmpty { return pageTitle }
        return displayHost
    }

    var displayHost: String {
        guard let url else { return "" }
        guard let host = url.host(), !host.isEmpty else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Navigation

    func open(_ input: String) {
        guard let url = GoogleURL.destination(for: input) else { return }
        load(url)
    }

    /// Steps back through the pages, then to the start page.
    func goBack() {
        guard canGoBack else { return }
        toolbarsCollapsed = false
        if errorMessage != nil {
            // The page that failed never opened, so going back means the page before it.
            errorMessage = nil
            returnToOpenPage()
        } else if webCanGoBack {
            webView?.goBack()
        } else {
            goHome()
        }
    }

    func goForward() {
        guard canGoForward else { return }
        if showsHome {
            showsHome = false
            url = committedURL
        } else {
            errorMessage = nil
            webView?.goForward()
        }
    }

    func reload() {
        guard !showsHome else { return }
        if errorMessage != nil, let requestedURL {
            load(requestedURL)
        } else {
            webView?.reload()
        }
    }

    func stop() {
        webView?.stopLoading()
    }

    /// Shows the address of the page that is still open after another one didn't load.
    private func returnToOpenPage() {
        url = committedURL
        updateSecurity(hasOnlySecureContent: webView?.hasOnlySecureContent == true)
        if committedURL == nil { goHome() }
    }

    private func goHome() {
        webView?.stopLoading()
        webView?.pauseAllMediaPlayback()
        webView?.setCameraCaptureState(.none)
        webView?.setMicrophoneCaptureState(.none)
        showsHome = true
    }

    func expandToolbars() {
        guard toolbarsCollapsed else { return }
        scrollAnchor = webView?.scrollView.contentOffset.y ?? 0
        withAnimation(Motion.toolbars) { toolbarsCollapsed = false }
    }

    /// Lets the keyboard scroll the page instead of typing in the address bar.
    func focusPage() {
        guard !showsHome else { return }
        // A web view that isn't on screen yet can't take the focus, so try again once it is.
        wantsFocus = webView?.becomeFirstResponder() != true
    }

    /// Prepares a tab restored from the saved session. Only the visible tab loads at launch;
    /// the others wait until they are shown.
    func restore(url: URL, loadNow: Bool) {
        guard showsHome, webView == nil else { return }
        if loadNow {
            load(url)
        } else {
            pendingRestoreURL = url
            requestedURL = url
            self.url = url
            showsHome = false
        }
    }

    /// Call when the tab comes on screen. Loads the page again if iOS dropped it.
    func becameVisible() {
        showPictureUntilDrawn()
        if let pendingRestoreURL {
            self.pendingRestoreURL = nil
            load(pendingRestoreURL)
            return
        }
        guard needsReload else { return }
        needsReload = false
        webView?.reload()
    }

    /// WebKit throws away the drawing of a page that is off screen and needs a moment to redo it.
    private func showPictureUntilDrawn() {
        guard let webView, webView.window == nil, !showsHome, errorMessage == nil, snapshot != nil else { return }
        let round = UUID()
        repaintRound = round
        isRepainting = true
        let finish = { [weak self] in
            guard let self, self.repaintRound == round else { return }
            self.isRepainting = false
        }
        // Frame callbacks only run once the page is being drawn again.
        webView.callAsyncJavaScript(
            "await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))",
            in: nil,
            in: .defaultClient
        ) { _ in finish() }
        Task {
            try? await Task.sleep(for: .seconds(4))
            finish()
        }
    }

    func load(_ url: URL) {
        if showsHome { discardWebView() }
        requestedURL = url
        self.url = url
        isSecure = false
        errorMessage = nil
        toolbarsCollapsed = false
        showsHome = false
        requestedNavigation = (webView ?? makeWebView(WKWebViewConfiguration())).load(URLRequest(url: url))
    }

    // MARK: Web view

    @discardableResult
    func makeWebView(_ configuration: WKWebViewConfiguration) -> WKWebView {
        configuration.allowsInlineMediaPlayback = true
        // Without this suffix many sites, Google included, serve a stripped-down page.
        configuration.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isFindInteractionEnabled = true

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        observe(webView)
        self.webView = webView
        showsHome = false
        return webView
    }

    /// Starts over, so that Back returns to the start page and not to what was open before it.
    private func discardWebView() {
        observers.removeAll()
        webView?.stopLoading()
        webView = nil
        committedURL = nil
        pageTitle = nil
        icon = nil
        iconHost = nil
        webCanGoBack = false
        webCanGoForward = false
    }

    private func observe(_ webView: WKWebView) {
        observers = [
            webView.publisher(for: \.url).sink { [weak self] in self?.urlChanged(to: $0) },
            webView.publisher(for: \.title).sink { [weak self] in self?.pageTitle = $0 },
            webView.publisher(for: \.isLoading).sink { [weak self] in self?.isLoading = $0 },
            webView.publisher(for: \.estimatedProgress).sink { [weak self] in self?.progress = $0 },
            webView.publisher(for: \.canGoBack).sink { [weak self] in self?.webCanGoBack = $0 },
            webView.publisher(for: \.canGoForward).sink { [weak self] in self?.webCanGoForward = $0 },
            webView.publisher(for: \.hasOnlySecureContent).sink { [weak self] in
                self?.updateSecurity(hasOnlySecureContent: $0)
            },
            webView.scrollView.publisher(for: \.contentOffset).sink {
                [weak self, weak scrollView = webView.scrollView] offset in
                guard let self, let scrollView else { return }
                self.scrolled(to: offset.y, in: scrollView)
            },
        ]
    }

    /// Follows changes within the open site only. Other sites count once they have loaded.
    private func urlChanged(to newURL: URL?) {
        guard errorMessage == nil, let newURL, let committedURL,
              newURL.scheme == committedURL.scheme,
              newURL.host() == committedURL.host(),
              newURL.port == committedURL.port
        else { return }
        self.committedURL = newURL
        url = newURL
        updateSecurity(hasOnlySecureContent: webView?.hasOnlySecureContent == true)
    }

    private func updateSecurity(hasOnlySecureContent: Bool) {
        isSecure = hasOnlySecureContent && committedURL?.scheme == "https" && url == committedURL
    }

    /// Gets the site's icon from the site itself, without storing anything.
    private func loadIcon() {
        guard let committedURL, let host = committedURL.host(), host != iconHost,
              let iconURL = URL(string: "/favicon.ico", relativeTo: committedURL)
        else { return }
        iconHost = host
        icon = nil
        Task { [weak self] in
            guard let (data, _) = try? await Self.iconSession.data(from: iconURL),
                  let image = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 48, height: 48))
            else { return }
            if self?.iconHost == host { self?.icon = image }
        }
    }

    private static let iconSession = URLSession(configuration: .ephemeral)

    /// Hides the toolbars when reading down the page and brings them back on the way up.
    private func scrolled(to y: CGFloat, in scrollView: UIScrollView) {
        guard scrollView.isDragging || scrollView.isDecelerating else { return }
        // Ignore the bounce at both ends of the page.
        let y = min(max(y, 0), max(0, scrollView.contentSize.height - scrollView.bounds.height))
        if toolbarsCollapsed {
            scrollAnchor = max(scrollAnchor, y)
            if y <= 0 || y < scrollAnchor - 30 { expandToolbars() }
        } else {
            scrollAnchor = max(0, min(scrollAnchor, y))
            let isLongPage = scrollView.contentSize.height > scrollView.bounds.height * 1.5
            if isLongPage, y > scrollAnchor + 50 {
                scrollAnchor = y
                withAnimation(Motion.toolbars) { toolbarsCollapsed = true }
            }
        }
    }

    @objc private func pulledToRefresh(_ sender: UIRefreshControl) {
        reload()
        sender.endRefreshing()
    }

    private func loadFailed(_ navigation: WKNavigation?, with error: Error, beforeOpening: Bool) {
        let error = error as NSError
        // Stopping a load, handing a link to another app and playing a media file are not failures.
        let wasCancelled = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
        let isHarmless = error.domain == "WebKitErrorDomain" && [102, 204].contains(error.code)
        if wasCancelled || isHarmless {
            // A newer load may have replaced this one. Only undo the address if none did.
            if beforeOpening, navigation === requestedNavigation {
                returnToOpenPage()
            }
            return
        }
        guard beforeOpening else { return }
        let failedURL = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? requestedURL
        requestedURL = failedURL
        url = failedURL
        isSecure = false
        errorMessage = error.localizedDescription
        expandToolbars()
    }
}

extension BrowserTab: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        let isLink = navigationAction.navigationType == .linkActivated

        // Links such as mailto: belong to other apps. Scripts can fake a tap, so ask first.
        guard ["http", "https", "about", "data", "blob"].contains(scheme) else {
            if isLink, webView.window != nil { appLink = url }
            decisionHandler(.cancel)
            return
        }

        // Command-click opens a background tab.
        if #available(iOS 18.4, *), isLink, navigationAction.modifierFlags.contains(.command) {
            let tab = BrowserTab()
            tab.load(url)
            openTab?(tab, false)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
        expandToolbars()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        scrollAnchor = 0
        requestedNavigation = nil
        committedURL = webView.url
        url = webView.url
        updateSecurity(hasOnlySecureContent: webView.hasOnlySecureContent)
        if wantsFocus { focusPage() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadIcon()
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        loadFailed(navigation, with: error, beforeOpening: true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadFailed(navigation, with: error, beforeOpening: false)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Off screen, wait until the tab is needed. On screen, try once, then say so.
        guard webView.window != nil else {
            needsReload = true
            return
        }
        if Date.now.timeIntervalSince(lastCrash) < 30 {
            requestedURL = committedURL
            errorMessage = "The page keeps running out of memory."
        } else {
            webView.reload()
        }
        lastCrash = .now
    }
}

extension BrowserTab: WKUIDelegate {
    /// Links that ask for a new window open in a new tab.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let tab = BrowserTab()
        let newWebView = tab.makeWebView(configuration)
        tab.url = URL(string: "about:blank")
        openTab?(tab, true)
        return newWebView
    }

    func webViewDidClose(_ webView: WKWebView) {
        closeTab?(self)
    }
}
