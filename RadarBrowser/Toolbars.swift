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
                ToolbarButton(
                    title: tab.isLoading ? "Stop" : "Reload",
                    icon: tab.isLoading ? "xmark" : "arrow.clockwise",
                    action: tab.isLoading ? tab.stop : tab.reload
                )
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
            Color.toolbarLine.frame(height: 0.5)
        }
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
                    Image(systemName: tab.isSecure ? "lock.fill" : "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.icon)
                    Text(tab.displayHost)
                        .font(.system(size: 16, weight: .medium))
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
            .buttonStyle(LocationBarStyle())
            .hoverEffect()
            .accessibilityLabel("Address bar")
            .accessibilityValue(tab.displayHost)

            if !isCollapsed, let url = tab.url {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.closeIcon)
                        .frame(width: 44, height: 42)
                        .contentShape(Rectangle())
                }
                .hoverEffect()
                .accessibilityLabel("Share")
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
        .overlay(alignment: .top) { Color.toolbarLine.frame(height: 0.5) }
    }
}

struct ToolbarButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: Metrics.toolbarIcon))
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
                .font(.system(size: 13, weight: .semibold))
                .minimumScaleFactor(0.1)
                .lineLimit(1)
                .frame(width: 14, height: 14)
                .frame(width: 22, height: 22)
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(lineWidth: 2) }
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
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.4)
            .frame(width: 48, height: 44)
            .contentShape(Rectangle())
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 13))
            .hoverEffect()
    }
}

/// Darkens the address bar while it is pressed, as Chrome does.
private struct LocationBarStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay { Capsule().fill(Color.black.opacity(configuration.isPressed ? 0.07 : 0)) }
            .animation(.linear(duration: configuration.isPressed ? 0.1 : 0.2), value: configuration.isPressed)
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
        GeometryReader { proxy in
            let room = proxy.size.width - 32 - 50
            let count = CGFloat(store.tabs.count)
            let width = min(max((room - (count - 1) * 6) / count, 132), 233)
            ScrollViewReader { scroll in
                HStack(spacing: 4) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.tabs) { tab in
                                TabStripItem(store: store, tab: tab, isSelected: tab === store.selectedTab)
                                    .frame(width: width, height: 40)
                            }
                        }
                    }
                    .frame(maxWidth: count * (width + 6) - 6)
                    Button { store.newTab() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.closeIcon)
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .hoverEffect()
                    .accessibilityLabel("New Tab")
                    Spacer(minLength: 0)
                }
                .onChange(of: store.selectedTab.id) { _, id in
                    withAnimation { scroll.scrollTo(id) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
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
        HStack(spacing: 8) {
            Button { store.select(tab) } label: {
                HStack(spacing: 8) {
                    SiteIcon(tab: tab)
                    Text(tab.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.closeIcon)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            Button { store.close(tab) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.closeIcon)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel("Close \(tab.title)")
        }
        .padding(.leading, 12)
        .background(
            Color.toolbar.opacity(isSelected ? 1 : 0),
            in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16)
        )
        .overlay(alignment: .trailing) {
            if !isSelected {
                Capsule()
                    .fill(Color.closeIcon.opacity(0.3))
                    .frame(width: 2, height: 18)
                    .offset(x: 4)
            }
        }
        .hoverEffect(.highlight)
    }
}

/// The site's own icon, or a globe.
struct SiteIcon: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        Group {
            if let icon = tab.icon, !tab.showsHome {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            } else {
                Image(systemName: "globe")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.closeIcon)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}
