import SwiftUI

/// The start page: the logo and the search box, which slides up when tapped.
struct HomeView: View {
    @ObservedObject var store: BrowserStore
    let layout: BrowserLayout

    private var logoTop: CGFloat {
        switch layout {
        case .phone: 100
        case .phoneLandscape: 12
        case .tablet: 88
        }
    }

    private var logoHeight: CGFloat { layout == .phoneLandscape ? 40 : 56 }
    private var logoGap: CGFloat { layout == .phoneLandscape ? 20 : 40 }

    var body: some View {
        VStack(spacing: logoGap) {
            Image("GoogleLogo")
                .resizable()
                .scaledToFit()
                .frame(height: logoHeight)
                .accessibilityLabel("Google")
                .opacity(store.isEditing ? 0 : 1)
            Button(action: store.startEditing) {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 19))
                        .foregroundStyle(Color.icon)
                    Text("Search or type URL")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .frame(height: store.isEditing ? Metrics.locationBar : 60)
                .background(Color.field, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .padding(.horizontal, store.isEditing ? 10 : 24)
            .frame(maxWidth: store.isEditing ? Metrics.locationBarMaxWidth : 480)
        }
        .padding(.top, logoTop)
        .offset(y: store.isEditing ? -(logoTop + logoHeight + logoGap) + 4 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
