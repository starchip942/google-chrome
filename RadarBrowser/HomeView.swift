import SwiftUI

/// The start page: the logo and the search box, which slides up when tapped.
struct HomeView: View {
    @ObservedObject var store: BrowserStore
    let layout: BrowserLayout

    private var logoTop: CGFloat {
        switch layout {
        case .phone: 70
        case .phoneLandscape: 10
        case .tablet: 162
        }
    }

    private var logoHeight: CGFloat { layout == .tablet ? 68 : layout == .phone ? 50 : 36 }
    private var logoGap: CGFloat { layout == .tablet ? 43 : layout == .phone ? 36 : 20 }
    private var boxHeight: CGFloat { layout == .tablet ? 48 : layout == .phone ? 72 : 48 }

    var body: some View {
        VStack(spacing: logoGap) {
            Image("GoogleLogo")
                .resizable()
                .scaledToFit()
                .frame(height: logoHeight)
                .accessibilityLabel("Google")
                .opacity(store.isEditing ? 0 : 1)
            Button(action: store.startEditing) {
                HStack(spacing: 12) {
                    if layout != .tablet {
                        Image("GoogleG")
                            .resizable()
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                    }
                    Text(layout == .tablet ? "Search or type URL" : "Search Google or type URL")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, store.isEditing ? 14 : 22)
                .frame(height: store.isEditing ? Metrics.locationBar : boxHeight)
                .background {
                    LinearGradient(
                        colors: [.searchBoxTop, .searchBoxBottom], startPoint: .top, endPoint: .bottom
                    )
                    .clipShape(Capsule())
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .padding(.horizontal, store.isEditing ? 10 : 16)
            .frame(maxWidth: store.isEditing ? Metrics.locationBarMaxWidth : 432 + 32)
        }
        .padding(.top, logoTop)
        .offset(y: store.isEditing ? -(logoTop + logoHeight + logoGap) + 4 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
