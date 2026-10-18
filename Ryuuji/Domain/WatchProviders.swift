import Foundation

/// One streaming service as TMDB lists it.
nonisolated struct ProviderInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// TMDB `provider_id`.
    var id: Int
    var name: String
    var logoPath: String?
    var displayPriority: Int
}

/// A title's cached flatrate providers for one region (where-to-watch spec).
nonisolated struct WatchProviderData: Codable, Sendable, Equatable {
    var region: String
    var fetchedAt: Date
    /// Flatrate providers only, sorted by display priority.
    var providers: [ProviderInfo]
    /// The title's JustWatch-backed TMDB watch page for this region.
    var link: String?

    func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func decode(_ data: Data) -> WatchProviderData? {
        guard !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(WatchProviderData.self, from: data)
    }
}

/// Where-to-watch preferences, stored in UserDefaults.
nonisolated enum WhereToWatch {
    static let regionKey = "providerRegion"
    static let myServicesKey = "myServices"
    static let defaultRegion = "US"
    static let regions = ["US", "CA", "GB", "JP", "AU", "DE", "FR", "IT", "ES", "BR", "MX"]
    static let justWatchURL = URL(string: "https://www.justwatch.com")!

    /// My services are stored as comma-separated TMDB provider ids, e.g. "8,15,283".
    static func decodeServices(_ raw: String) -> Set<Int> {
        Set(raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
    }

    static func encodeServices(_ ids: Set<Int>) -> String {
        ids.sorted().map(String.init).joined(separator: ",")
    }

    static func regionName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    static func region(in defaults: UserDefaults) -> String {
        defaults.string(forKey: regionKey) ?? defaultRegion
    }
}

/// Which badges a row shows (where-to-watch spec: region check, My services filter, 5 + "+N more").
nonisolated struct ProviderBadges: Equatable {
    static let maxShown = 5

    var shown: [ProviderInfo]
    var overflow: Int

    var isEmpty: Bool { shown.isEmpty }

    /// Badges for `data` given the current settings. An empty `myServices` shows nothing, as
    /// does data cached for another region.
    static func make(_ data: WatchProviderData?, region: String, myServices: Set<Int>) -> ProviderBadges {
        guard let data, data.region == region else { return ProviderBadges(shown: [], overflow: 0) }
        let matching = data.providers
            .filter { myServices.contains($0.id) }
            .sorted { ($0.displayPriority, $0.name) < ($1.displayPriority, $1.name) }
        return ProviderBadges(shown: Array(matching.prefix(maxShown)), overflow: max(0, matching.count - maxShown))
    }
}

/// Converts raw TMDB provider responses into cached values.
nonisolated enum WatchProviderMapper {
    /// Flatrate providers for `region`; empty when TMDB has no entry for the region.
    static func data(from response: TMDBWatchProvidersResponse, region: String, fetchedAt: Date) -> WatchProviderData {
        let entry = response.results[region]
        let providers = (entry?.flatrate ?? [])
            .map { provider(from: $0, region: region) }
            .sorted { ($0.displayPriority, $0.name) < ($1.displayPriority, $1.name) }
        return WatchProviderData(region: region, fetchedAt: fetchedAt, providers: providers, link: entry?.link)
    }

    /// Movie and TV provider lists merged by id, sorted by the region's display priority,
    /// then name.
    static func catalog(from lists: [TMDBProviderListResponse], region: String) -> [ProviderInfo] {
        var byId: [Int: ProviderInfo] = [:]
        for list in lists {
            for raw in list.results {
                let info = provider(from: raw, region: region)
                if let existing = byId[info.id], existing.displayPriority <= info.displayPriority { continue }
                byId[info.id] = info
            }
        }
        return byId.values.sorted {
            ($0.displayPriority, $0.name.localizedLowercase) < ($1.displayPriority, $1.name.localizedLowercase)
        }
    }

    private static func provider(from raw: TMDBProvider, region: String) -> ProviderInfo {
        ProviderInfo(
            id: raw.providerId,
            name: raw.providerName,
            logoPath: raw.logoPath,
            displayPriority: raw.displayPriorities?[region] ?? raw.displayPriority ?? Int.max
        )
    }
}
