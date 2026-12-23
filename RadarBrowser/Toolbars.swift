import SwiftUI

/// The address bar. On iPad and in landscape it also holds the buttons.
struct TopBar: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let layout: BrowserLayout
    let isCollapsed: Bool

    private var height: CGFloat {
        if isCollapsed { return Metrics.topBarCollapsed }
        return layout == .phone ? Metrics.topBar : Metrics.topBarWide
    }

    var body: some View {
        HStack(spacing: 9) {
            if layout != .phone {
                ToolbarButton.back(tab)
                ToolbarButton.forward(tab)
                ToolbarButton(title: "Reload", icon: "arrow.clockwise", action: tab.reload)
                    .disabled(tab.showsHome)
                Spacer(minLength: 0)
            }
            if !tab.showsHome {
                locationBar
            }
            if layout != .phone {
                Spacer(minLength: 0)
                if layout == .phoneLandscape {
                    ToolbarButton(title: "New Tab", icon: "plus") { store.newTab() }
                }
                TabsButton(store: store)
                ToolbarButton.settings(store)
            }
        }
        .padding(.horizontal, layout == .tablet ? 16 : 10)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .overlay(alignment: .bottom) {
            ProgressBar(progress: tab.progress, isLoading: tab.isLoading && !tab.showsHome)
        }
    }

    private var locationBar: some View {
        ZStack {
            Button {
                if isCollapsed {
                    tab.expandToolbars()
                } else {
                    store.startEditing()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: tab.url?.scheme == "https" ? "lock.fill" : "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.icon)
                    Text(tab.displayHost)
                        .font(.system(size: 17))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                .padding(.horizontal, 44)
                .scaleEffect(isCollapsed ? 0.75 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.field.opacity(isCollapsed ? 0 : 1), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel("Address bar")
            .accessibilityValue(tab.displayHost)

            if layout == .phone, !isCollapsed {
                Button(action: tab.isLoading ? tab.stop : tab.reload) {
                    Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.icon)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tab.isLoading ? "Stop" : "Reload")
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: layout == .phone ? .infinity : Metrics.locationBarMaxWidth)
        .frame(height: isCollapsed
            ? Metrics.topBarCollapsed
            : layout == .phone ? Metrics.locationBar : Metrics.locationBarWide)
    }
}

/// The iPhone's bottom toolbar.
struct BottomBar: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab

    var body: some View {
        HStack(spacing: 0) {
            Group {
                ToolbarButton.back(tab)
                ToolbarButton.forward(tab)
                ToolbarButton(title: "New Tab", icon: "plus") { store.newTab() }
                TabsButton(store: store)
                ToolbarButton.settings(store)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 10)
        .frame(height: Metrics.bottomBar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct ToolbarButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 21))
        }
        .buttonStyle(ToolbarButtonStyle())
        .accessibilityLabel(title)
    }

    @MainActor static func back(_ tab: BrowserTab) -> some View {
        ToolbarButton(title: "Back", icon: "chevron.backward", action: tab.goBack)
            .disabled(!tab.canGoBack)
    }

    @MainActor static func forward(_ tab: BrowserTab) -> some View {
        ToolbarButton(title: "Forward", icon: "chevron.forward", action: tab.goForward)
            .disabled(!tab.canGoForward)
    }

    /// Sits where Chrome has its "more" menu, but opens the settings directly.
    @MainActor static func settings(_ store: BrowserStore) -> some View {
        ToolbarButton(title: "Settings", icon: "ellipsis") { store.showsSettings = true }
    }
}

/// The rounded square with the number of open tabs.
struct TabsButton: View {
    @ObservedObject var store: BrowserStore

    var body: some View {
        Button(action: store.openGrid) {
            Text(store.tabs.count > 99 ? ":)" : "\(store.tabs.count)")
                .font(.system(size: 12, weight: .bold))
                .monospacedDigit()
                .frame(width: 21, height: 21)
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(lineWidth: 2) }
        }
        .buttonStyle(ToolbarButtonStyle())
        .accessibilityLabel("Show tabs")
        .accessibilityValue("\(store.tabs.count)")
    }
}

struct ToolbarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.icon)
            .opacity(isEnabled ? (configuration.isPressed ? 0.4 : 1) : 0.3)
            .frame(width: 48, height: 44)
            .contentShape(Rectangle())
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 13))
            .hoverEffect()
    }
}

/// The blue loading line under the address bar.
private struct ProgressBar: View {
    let progress: Double
    let isLoading: Bool

    var body: some View {
        GeometryReader { proxy in
            Color.accentColor
                .frame(width: proxy.size.width * min(max(progress, 0), 1))
        }
        .frame(height: 2)
        .animation(.easeOut(duration: 0.25), value: progress)
        .opacity(isLoading ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: isLoading)
        .accessibilityHidden(true)
    }
}

/// The iPad's row of tabs.
struct TabStrip: View {
    @ObservedObject var store: BrowserStore

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(store.tabs) { tab in
                            TabStripItem(store: store, tab: tab, isSelected: tab === store.selectedTab)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .onChange(of: store.selectedTab.id) { _, id in
                    withAnimation { scroll.scrollTo(id) }
                }
            }
            ToolbarButton(title: "New Tab", icon: "plus") { store.newTab() }
        }
        .frame(height: 44)
        .background(Color.tabStrip.ignoresSafeArea(edges: .top))
    }
}

private struct TabStripItem: View {
    let store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 4) {
            Button { store.select(tab) } label: {
                Text(tab.title)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            Button { store.close(tab) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.icon)
                    .frame(width: 32, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel("Close \(tab.title)")
        }
        .padding(.leading, 14)
        .padding(.trailing, 2)
        .frame(width: 210, height: 36)
        .background(Color.page.opacity(isSelected ? 1 : 0), in: RoundedRectangle(cornerRadius: 10))
        .hoverEffect(.highlight)
    }
}
