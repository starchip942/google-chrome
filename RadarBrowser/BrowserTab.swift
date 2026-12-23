import Combine
import SwiftUI
import UIKit
import WebKit

/// One tab: the start page until something is opened, then a web page.
/// Nothing here is written to disk, so tabs and visited pages are gone after a restart.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    @Published private(set) var webView: WKWebView?
    @Published private(set) var showsHome = true
    @Published private(set) var url: URL?
    @Published private(set) var pageTitle: String?
    @Published private(set) var isLoading = false
    @Published private(set) var progress = 0.0
    @Published private(set) var errorMessage: String?
    @Published private(set) var toolbarsCollapsed = false
    @Published var snapshot: UIImage?
    @Published private var webCanGoBack = false
    @Published private var webCanGoForward = false

    /// Called when a page wants another tab. The flag says whether to switch to it.
    var openTab: ((BrowserTab, Bool) -> Void)?

    private var requestedURL: URL?
    private var scrollAnchor: CGFloat = 0
    private var scrollObserver: AnyCancellable?

    var canGoBack: Bool { !showsHome }
    var canGoForward: Bool { showsHome ? webView != nil : webCanGoForward }

    var title: String {
        if showsHome { return "New Tab" }
        if let pageTitle, !pageTitle.isEmpty { return pageTitle }
        return displayHost
    }

    var displayHost: String {
        let host = url?.host() ?? ""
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
        errorMessage = nil
        toolbarsCollapsed = false
        if webCanGoBack {
            webView?.goBack()
        } else {
            webView?.stopLoading()
            webView?.pauseAllMediaPlayback()
            showsHome = true
        }
    }

    func goForward() {
        guard canGoForward else { return }
        if showsHome {
            showsHome = false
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

    func expandToolbars() {
        guard toolbarsCollapsed else { return }
        scrollAnchor = webView?.scrollView.contentOffset.y ?? 0
        withAnimation(Motion.toolbars) { toolbarsCollapsed = false }
    }

    /// Lets the keyboard scroll the page instead of typing in the address bar.
    func focusPage() {
        guard !showsHome else { return }
        webView?.becomeFirstResponder()
    }

    func load(_ url: URL) {
        requestedURL = url
        errorMessage = nil
        toolbarsCollapsed = false
        showsHome = false
        (webView ?? makeWebView(WKWebViewConfiguration())).load(URLRequest(url: url))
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

        webView.publisher(for: \.url).assign(to: &$url)
        webView.publisher(for: \.title).assign(to: &$pageTitle)
        webView.publisher(for: \.isLoading).assign(to: &$isLoading)
        webView.publisher(for: \.estimatedProgress).assign(to: &$progress)
        webView.publisher(for: \.canGoBack).assign(to: &$webCanGoBack)
        webView.publisher(for: \.canGoForward).assign(to: &$webCanGoForward)
        scrollObserver = webView.scrollView.publisher(for: \.contentOffset)
            .sink { [weak self, weak scrollView = webView.scrollView] offset in
                guard let self, let scrollView else { return }
                self.scrolled(to: offset.y, in: scrollView)
            }

        self.webView = webView
        showsHome = false
        return webView
    }

    /// Hides the toolbars when reading down the page and brings them back on the way up.
    private func scrolled(to y: CGFloat, in scrollView: UIScrollView) {
        guard scrollView.isDragging || scrollView.isDecelerating else { return }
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

    private func show(_ error: Error) {
        let error = error as NSError
        // Stopping a load, or handing a link to another app, is not a failure.
        let wasCancelled = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
        let wasInterrupted = error.domain == "WebKitErrorDomain" && error.code == 102
        guard !wasCancelled, !wasInterrupted else { return }
        if let failedURL = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL {
            requestedURL = failedURL
        }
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
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let isTap = navigationAction.navigationType == .linkActivated

        // Links such as mailto: belong to other apps. Only follow them on a tap.
        let otherApps = ["mailto", "tel", "sms", "facetime", "maps", "itms-apps"]
        if let scheme = url.scheme?.lowercased(), otherApps.contains(scheme) {
            if isTap { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
            return
        }

        // Command-click opens a background tab.
        if #available(iOS 18.4, *), isTap, navigationAction.modifierFlags.contains(.command) {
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
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        show(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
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
        openTab?(tab, true)
        return newWebView
    }
}
