import SwiftUI

/// All open tabs as cards.
struct TabGridView: View {
    /// Matches the browser's space, but is not affected by the grid's own zoom.
    static let space = "grid"

    @ObservedObject var store: BrowserStore
    let isCompact: Bool
    /// Light or dark for the cards. The grid around them is always black.
    let cardScheme: ColorScheme

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                TabCountPill(count: store.tabs.count)
                if !isCompact {
                    doneButton.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16)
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
                                    .environment(\.colorScheme, cardScheme)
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

            if isCompact {
                ZStack {
                    NewTabButton(diameter: 38, icon: 24) { store.newTab() }
                    doneButton.frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !isCompact {
                NewTabButton(diameter: 52, icon: 34) { store.newTab() }
                    .padding(20)
            }
        }
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
    }

    private var doneButton: some View {
        Button("Done") { store.select(store.selectedTab) }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(Color.white)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .hoverEffect()
    }

    private func columnCount(for width: CGFloat) -> Int {
        width < 500 ? 2 : width < 1000 ? 3 : 4
    }
}

/// The white pill with the number of tabs at the top of the grid.
private struct TabCountPill: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 13, weight: .semibold))
            .minimumScaleFactor(0.1)
            .lineLimit(1)
            .frame(width: 15, height: 15)
            .frame(width: 24, height: 24)
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(lineWidth: 2) }
            .foregroundStyle(Color.black)
            .frame(width: 65, height: 40)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 13))
            .padding(2)
            .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 15))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) open tabs")
    }
}

private struct NewTabButton: View {
    let diameter: CGFloat
    let icon: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: icon))
                .foregroundStyle(Color.black)
                .frame(width: diameter, height: diameter)
                .background(Color.gridBlue, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityLabel("New Tab")
    }
}

private struct TabCell: View {
    let store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                SiteIcon(tab: tab)
                    .padding(.leading, 9)
                Text(tab.title)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button { store.close(tab) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.closeIcon)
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
        .background(Color.toolbar)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cellCorner))
        .overlay {
            if isSelected {
                // A 5 point ring with a 2 point gap around the cell.
                RoundedRectangle(cornerRadius: Metrics.cellCorner + 7)
                    .strokeBorder(Color.gridBlue, lineWidth: 5)
                    .padding(-7)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 4)
        .contentShape(RoundedRectangle(cornerRadius: Metrics.cellCorner))
        .onTapGesture { store.select(tab) }
        .hoverEffect(.lift)
        .accessibilityElement(children: .contain)
        .accessibilityAction { store.select(tab) }
    }
}
