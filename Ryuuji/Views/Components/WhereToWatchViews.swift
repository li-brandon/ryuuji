import SwiftUI

/// One provider's logo, or its name when there's no logo or it fails to load.
struct ProviderBadgeView: View {
    enum Size {
        case small, medium

        var points: CGFloat { self == .small ? 20 : 32 }
    }

    let provider: ProviderInfo
    var size: Size = .small

    var body: some View {
        Group {
            if let url = TMDBImage.url(provider.logoPath, size: .logo) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                            .frame(width: size.points, height: size.points)
                            .clipShape(RoundedRectangle(cornerRadius: size.points * 0.22))
                    case .failure:
                        nameTag
                    default:
                        RoundedRectangle(cornerRadius: size.points * 0.22)
                            .fill(.quaternary)
                            .frame(width: size.points, height: size.points)
                    }
                }
            } else {
                nameTag
            }
        }
        .help(provider.name)
        .accessibilityLabel(provider.name)
    }

    private var nameTag: some View {
        TagView(text: provider.name, tint: .secondary)
            .lineLimit(1)
    }
}

/// A title's badges for providers in My services, in the current region (where-to-watch
/// spec). Renders nothing when none match.
struct ProviderBadgeRow: View {
    let data: WatchProviderData?
    var size: ProviderBadgeView.Size = .small

    @AppStorage(WhereToWatch.regionKey) private var region = WhereToWatch.defaultRegion
    @AppStorage(WhereToWatch.myServicesKey) private var myServicesRaw = ""

    var body: some View {
        let badges = ProviderBadges.make(data, region: region, myServices: WhereToWatch.decodeServices(myServicesRaw))
        if !badges.isEmpty {
            HStack(spacing: size == .small ? 4 : 6) {
                ForEach(badges.shown) { ProviderBadgeView(provider: $0, size: size) }
                if badges.overflow > 0 {
                    Text("+\(badges.overflow) more")
                        .font(size == .small ? .caption2 : .caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Streaming on " + badges.shown.map(\.name).joined(separator: ", "))
        }
    }
}

/// JustWatch attribution, required by TMDB's terms wherever provider data appears.
struct JustWatchAttribution: View {
    enum Style {
        /// "Powered by JustWatch" link under a title's badges.
        case link(URL?)
        /// One caption below a list whose rows show badges.
        case footer
        /// Caption under the My services picker.
        case serviceList
        /// Block in About, below the TMDB attribution.
        case about
    }

    let style: Style

    var body: some View {
        switch style {
        case .link(let url):
            Link("Powered by JustWatch", destination: url ?? WhereToWatch.justWatchURL)
                .font(.caption)
        case .footer:
            caption("Provider data powered by JustWatch")
        case .serviceList:
            caption("Service list powered by JustWatch")
        case .about:
            VStack(spacing: 6) {
                Text("Powered by JustWatch")
                    .font(.headline)
                Text("Where-to-watch data is provided by JustWatch through TMDB.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Link("justwatch.com", destination: WhereToWatch.justWatchURL)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text)
            Link("justwatch.com", destination: WhereToWatch.justWatchURL)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Puts the JustWatch footer under a list when any of `titles` shows badges.
struct JustWatchFooterModifier: ViewModifier {
    let titles: [Title]

    @AppStorage(WhereToWatch.regionKey) private var region = WhereToWatch.defaultRegion
    @AppStorage(WhereToWatch.myServicesKey) private var myServicesRaw = ""

    func body(content: Content) -> some View {
        let services = WhereToWatch.decodeServices(myServicesRaw)
        let showsBadges = !services.isEmpty && titles.contains {
            !ProviderBadges.make($0.watchProviders, region: region, myServices: services).isEmpty
        }
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if showsBadges {
                VStack(spacing: 0) {
                    Divider()
                    JustWatchAttribution(style: .footer)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .background(.bar)
            }
        }
    }
}

extension View {
    func justWatchFooter(for titles: [Title]) -> some View {
        modifier(JustWatchFooterModifier(titles: titles))
    }
}
