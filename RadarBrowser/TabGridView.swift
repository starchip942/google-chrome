import SwiftUI

/// All open tabs as cards.
struct TabGridView: View {
    /// Matches the browser's space, but is not affected by the grid's own zoom.
    static let space = "grid"

    @ObservedObject var store: BrowserStore

    var body: some View {
        VStack(spacing: 0) {
            Text(store.tabs.count == 1 ? "1 Tab" : "\(store.tabs.count) Tabs")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 52)

            GeometryReader { proxy in
                let columns = columnCount(for: proxy.size.width)
                let spacing = max(16, (proxy.size.width * 0.12 / CGFloat(columns + 1)).rounded(.down))
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(spacing: spacing), count: columns),
                            spacing: spacing
                        ) {
                            ForEach(store.tabs) { tab in
                                TabCell(store: store, tab: tab, isSelected: tab === store.selectedTab)
                                    .transition(.asymmetric(
                                        insertion: .scale(scale: 0.9).combined(with: .opacity),
                                        removal: .scale(scale: 0.01).combined(with: .opacity)
                                    ))
                            }
                        }
                        .padding(spacing)
                    }
                    .onAppear { scroll.scrollTo(store.selectedTab.id) }
                    .onChange(of: store.selectedTab.id) { _, id in scroll.scrollTo(id) }
                }
            }

            HStack {
                Color.clear.frame(width: 64, height: 1)
                Spacer()
                Button { store.newTab() } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 34))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.gridCell)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .accessibilityLabel("New Tab")
                Spacer()
                Button("Done") { store.select(store.selectedTab) }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.white)
                    .frame(width: 64, height: 44)
                    .contentShape(Rectangle())
                    .hoverEffect()
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
        }
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
    }

    private func columnCount(for width: CGFloat) -> Int {
        width < 500 ? 2 : width < 1000 ? 3 : 4
    }
}

private struct TabCell: View {
    let store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(tab.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.leading, 12)
                Spacer(minLength: 0)
                Button { store.close(tab) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.7))
                        .frame(width: 40, height: Metrics.cellHeader)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .accessibilityLabel("Close \(tab.title)")
            }
            .frame(height: Metrics.cellHeader)

            Color.page
                .overlay(alignment: .top) {
                    if let snapshot = tab.snapshot {
                        Image(uiImage: snapshot)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(TabGridView.space))
                } action: { frame in
                    store.cellFrames[tab.id] = frame
                }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .background(Color.gridCell)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cellCorner))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Metrics.cellCorner + 5)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(-5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Metrics.cellCorner))
        .onTapGesture { store.select(tab) }
        .hoverEffect(.lift)
        .accessibilityElement(children: .contain)
        .accessibilityAction { store.select(tab) }
    }
}
