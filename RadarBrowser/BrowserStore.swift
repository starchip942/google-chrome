import SwiftUI
import UIKit
import WebKit

/// The open tabs, and which screen is showing: a page, the tab grid, or a move between them.
@MainActor
final class BrowserStore: ObservableObject {
    @Published private(set) var tabs: [BrowserTab]
    @Published private(set) var selectedTab: BrowserTab {
        didSet { selectedTab.becameVisible() }
    }
    @Published var showsSettings = false
    @Published private(set) var isEditing = false

    /// The grid exists only while it is needed.
    @Published private(set) var gridIsMounted = false
    /// The page fills the screen (true) or sits in its grid cell (false).
    @Published private(set) var isExpanded = true
    @Published private(set) var pageIsVisible = true

    /// The page being covered while a new tab opens.
    @Published private(set) var coveredPage: UIImage?
    @Published private(set) var newTabHasSettled = true

    /// Where the grid cells and the page are, used to zoom between page and grid.
    var cellFrames: [BrowserTab.ID: CGRect] = [:]
    var contentFrame = CGRect.zero

    /// Views that mark the areas to take pictures of.
    weak var contentMarker: UIView?
    weak var pageMarker: UIView?

    private var isMoving = false

    init() {
        let tab = BrowserTab()
        tabs = [tab]
        selectedTab = tab
        connect(tab)
        clearCaches()
    }

    /// Cookies and website data stay, so sites keep working. Copies of visited pages don't.
    func clearCaches() {
        WKWebsiteDataStore.default().removeData(
            ofTypes: [
                WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
                WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeServiceWorkerRegistrations,
            ],
            modifiedSince: .distantPast,
            completionHandler: {}
        )
    }

    // MARK: Address bar

    func startEditing() {
        guard isExpanded, !isMoving else { return }
        selectedTab.expandToolbars()
        withAnimation(Motion.editing) { isEditing = true }
    }

    func stopEditing() {
        guard isEditing else { return }
        dismissKeyboard()
        withAnimation(Motion.editing) { isEditing = false }
        selectedTab.focusPage()
    }

    func submit(_ text: String) {
        selectedTab.open(text)
        stopEditing()
    }

    func search(_ text: String) {
        guard let url = GoogleURL.search(text) else { return }
        selectedTab.load(url)
        stopEditing()
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: Tabs

    func newTab(startEditing: Bool = false) {
        add(BrowserTab(), startEditing: startEditing)
    }

    func select(_ tab: BrowserTab) {
        guard !isMoving else { return }
        if gridIsMounted {
            closeGrid(showing: tab)
        } else if tab !== selectedTab {
            leavePage()
            selectedTab = tab
            focusPageAfterLayout()
        } else {
            stopEditing()
        }
    }

    func selectTab(offsetBy offset: Int) {
        guard let index = tabs.firstIndex(where: { $0 === selectedTab }) else { return }
        select(tabs[(index + offset + tabs.count) % tabs.count])
    }

    func selectTab(number: Int) {
        if number == 9 {
            select(tabs[tabs.count - 1])
        } else if tabs.indices.contains(number - 1) {
            select(tabs[number - 1])
        }
    }

    func close(_ tab: BrowserTab) {
        guard !isMoving, let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tab.stop()
        dismissKeyboard()
        isEditing = false
        withAnimation(gridIsMounted ? .default : nil) {
            tabs.remove(at: index)
            if tabs.isEmpty {
                let replacement = BrowserTab()
                connect(replacement)
                tabs = [replacement]
            }
            if tab === selectedTab {
                selectedTab = tabs[min(index, tabs.count - 1)]
            }
        }
        cellFrames[tab.id] = nil
        focusPageAfterLayout()
    }

    private func connect(_ tab: BrowserTab) {
        tab.closeTab = { [weak self] tab in self?.close(tab) }
        tab.openTab = { [weak self] newTab, switchToIt in
            guard let self else { return }
            if switchToIt, self.isExpanded, !self.isMoving {
                self.add(newTab)
            } else {
                self.connect(newTab)
                self.tabs.append(newTab)
            }
        }
    }

    private func add(_ tab: BrowserTab, startEditing: Bool = false) {
        guard !isMoving else { return }
        connect(tab)

        if gridIsMounted {
            withAnimation { tabs.append(tab) }
            closeGrid(showing: tab, startEditing: startEditing)
            return
        }

        let picture = UIAccessibility.isReduceMotionEnabled ? nil : self.picture(of: pageMarker)
        leavePage()
        tabs.append(tab)
        selectedTab = tab

        if let picture {
            isMoving = true
            coveredPage = picture
            newTabHasSettled = false
            afterLayout {
                withAnimation(Motion.newTab) {
                    self.newTabHasSettled = true
                } completion: {
                    if self.coveredPage === picture { self.coveredPage = nil }
                }
                // The spring's tail is barely visible, so don't hold up the next action for it.
                self.isMoving = false
                if startEditing { self.startEditing() }
            }
        } else if startEditing {
            self.startEditing()
        }
    }

    private func leavePage() {
        takeSnapshot()
        // A page that leaves the screen while it has the focus would keep swallowing shortcuts.
        dismissKeyboard()
        isEditing = false
    }

    private func focusPageAfterLayout() {
        afterLayout {
            if !self.isEditing, self.isExpanded, !self.showsSettings { self.selectedTab.focusPage() }
        }
    }

    // MARK: Tab grid

    func toggleGrid() {
        if gridIsMounted {
            select(selectedTab)
        } else {
            openGrid()
        }
    }

    func openGrid() {
        guard !gridIsMounted, !isMoving else { return }
        isMoving = true
        leavePage()
        selectedTab.expandToolbars()
        coveredPage = nil
        newTabHasSettled = true
        gridIsMounted = true
        afterLayout {
            withAnimation(self.motion(Motion.openGrid)) {
                self.isExpanded = false
            } completion: {
                self.pageIsVisible = false
                self.isMoving = false
            }
        }
    }

    private func closeGrid(showing tab: BrowserTab, startEditing: Bool = false) {
        isMoving = true
        selectedTab = tab
        pageIsVisible = true
        afterLayout {
            withAnimation(self.motion(Motion.closeGrid)) {
                self.isExpanded = true
            } completion: {
                self.gridIsMounted = false
                self.isMoving = false
                if startEditing {
                    self.startEditing()
                } else {
                    self.selectedTab.focusPage()
                }
            }
        }
    }

    private func motion(_ animation: Animation) -> Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : animation
    }

    /// Gives SwiftUI a moment to lay out new views, so there are frames to animate from.
    private func afterLayout(_ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(40))
            action()
        }
    }

    // MARK: Pictures

    private func takeSnapshot() {
        guard !isEditing, let picture = self.picture(of: contentMarker) else { return }
        // Grid cells are small, so keep a small picture.
        let width = min(picture.size.width, 400)
        let size = CGSize(width: width, height: width * picture.size.height / picture.size.width)
        selectedTab.snapshot = picture.preparingThumbnail(of: size)
    }

    private func picture(of marker: UIView?) -> UIImage? {
        guard let marker, let window = marker.window else { return nil }
        let area = marker.convert(marker.bounds, to: window)
        guard area.width > 1, area.height > 1 else { return nil }
        return UIGraphicsImageRenderer(size: area.size).image { _ in
            window.drawHierarchy(
                in: CGRect(origin: CGPoint(x: -area.minX, y: -area.minY), size: window.bounds.size),
                afterScreenUpdates: false
            )
        }
    }
}
