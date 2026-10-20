import Foundation
import Testing
@testable import Ryuuji

/// Where-to-watch decoding (fixtures from scripts/record-tmdb-fixtures.sh) and badge rules.
struct WatchProviderTests {
    let now = Date(timeIntervalSince1970: 1_780_000_000)

    // MARK: Per-title providers

    @Test func showProvidersKeepFlatrateOnlyInPriorityOrder() throws {
        let response = try FixtureFile.decode(TMDBWatchProvidersResponse.self, "tv-120089-watch-providers")
        #expect(response.id == 120089)
        #expect(Set(response.results.keys) == ["US", "GB", "JP"])

        let data = WatchProviderMapper.data(from: response, region: "US", fetchedAt: now)
        #expect(data.region == "US")
        #expect(data.fetchedAt == now)
        #expect(data.link?.contains("120089") == true)
        #expect(!data.providers.isEmpty)
        #expect(data.providers.map(\.displayPriority) == data.providers.map(\.displayPriority).sorted())
        #expect(data.providers.allSatisfy { $0.logoPath != nil })
        // Spy x Family's US buy-only stores must not appear.
        let names = data.providers.map(\.name)
        #expect(names.contains("Crunchyroll"))
        #expect(!names.contains("Amazon Video"))
        #expect(!names.contains("Apple TV Store"))
    }

    @Test func movieProvidersDecode() throws {
        let response = try FixtureFile.decode(TMDBWatchProvidersResponse.self, "movie-372058-watch-providers")
        let us = WatchProviderMapper.data(from: response, region: "US", fetchedAt: now)
        let jp = WatchProviderMapper.data(from: response, region: "JP", fetchedAt: now)
        #expect(response.id == 372058)
        #expect(!jp.providers.isEmpty)
        #expect(us.providers.allSatisfy { !$0.name.isEmpty })
    }

    @Test func regionWithoutEntryHasNoProviders() throws {
        let response = try FixtureFile.decode(TMDBWatchProvidersResponse.self, "tv-120089-watch-providers")
        let data = WatchProviderMapper.data(from: response, region: "ZZ", fetchedAt: now)
        #expect(data.region == "ZZ")
        #expect(data.providers.isEmpty)
        #expect(data.link == nil)
    }

    @Test func cachedDataRoundTrips() throws {
        let response = try FixtureFile.decode(TMDBWatchProvidersResponse.self, "tv-120089-watch-providers")
        let data = WatchProviderMapper.data(from: response, region: "GB", fetchedAt: now)
        let title = Title(tmdbId: 120089, kind: .show)
        #expect(title.watchProviders == nil)
        title.setWatchProviders(data)
        #expect(title.watchProviders == data)
    }

    // MARK: Provider catalog

    @Test func catalogMergesMovieAndTVListsById() throws {
        let movies = try FixtureFile.decode(TMDBProviderListResponse.self, "watch-providers-movie-US")
        let shows = try FixtureFile.decode(TMDBProviderListResponse.self, "watch-providers-tv-US")
        let catalog = WatchProviderMapper.catalog(from: [movies, shows], region: "US")

        let ids = catalog.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(Set(ids) == Set(movies.results.map(\.providerId)).union(shows.results.map(\.providerId)))
        // Sorted by the US display priority, so Netflix leads.
        #expect(catalog.first?.name == "Netflix")
        #expect(catalog.map(\.displayPriority) == catalog.map(\.displayPriority).sorted())
    }

    @Test func catalogCacheRoundTrips() throws {
        let defaults = try #require(UserDefaults(suiteName: "WatchProviderTests-\(UUID())"))
        #expect(ProviderCatalogCache.load(region: "US", defaults: defaults) == nil)
        let catalog = [ProviderInfo(id: 8, name: "Netflix", logoPath: "/n.png", displayPriority: 1)]
        ProviderCatalogCache.save(catalog, region: "US", defaults: defaults)
        #expect(ProviderCatalogCache.load(region: "US", defaults: defaults) == catalog)
        #expect(ProviderCatalogCache.load(region: "GB", defaults: defaults) == nil)
    }

    // MARK: Badges

    func data(_ ids: [Int], region: String = "US") -> WatchProviderData {
        WatchProviderData(
            region: region,
            fetchedAt: now,
            providers: ids.enumerated().map { ProviderInfo(id: $1, name: "P\($1)", logoPath: nil, displayPriority: $0) },
            link: nil
        )
    }

    @Test func badgesShowOnlyMyServices() {
        let badges = ProviderBadges.make(data([8, 15]), region: "US", myServices: [8])
        #expect(badges.shown.map(\.id) == [8])
        #expect(badges.overflow == 0)
    }

    @Test func noMatchShowsNothing() {
        #expect(ProviderBadges.make(data([15]), region: "US", myServices: [8]).isEmpty)
        #expect(ProviderBadges.make(nil, region: "US", myServices: [8]).isEmpty)
        #expect(ProviderBadges.make(data([]), region: "US", myServices: [8]).isEmpty)
    }

    @Test func emptyMyServicesShowsNothing() {
        #expect(ProviderBadges.make(data([8, 15]), region: "US", myServices: []).isEmpty)
    }

    @Test func otherRegionDataIsHidden() {
        #expect(ProviderBadges.make(data([8]), region: "GB", myServices: [8]).isEmpty)
    }

    @Test func atMostFiveBadgesThenOverflow() {
        let ids = [1, 2, 3, 4, 5, 6]
        let badges = ProviderBadges.make(data(ids), region: "US", myServices: Set(ids))
        #expect(badges.shown.map(\.id) == [1, 2, 3, 4, 5])
        #expect(badges.overflow == 1)
    }

    @Test func myServicesStorageFormat() {
        #expect(WhereToWatch.decodeServices("") == [])
        #expect(WhereToWatch.decodeServices("8, 15,x,283") == [8, 15, 283])
        #expect(WhereToWatch.encodeServices([283, 8, 15]) == "8,15,283")
    }
}
