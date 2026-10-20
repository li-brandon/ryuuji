import Foundation
import SwiftData
import Synchronization
import Testing
@testable import Ryuuji

/// Refresh scenarios from specs/title-metadata and specs/list-status.
struct MetadataRefresherTests {
    let container: ModelContainer
    let context: ModelContext
    let client = FakeTMDBClient()
    let now = Date(timeIntervalSince1970: 1_780_000_000)

    init() throws {
        container = try RyuujiStore.makeContainer(inMemory: true)
        context = ModelContext(container)
    }

    func refresher() -> MetadataRefresher {
        MetadataRefresher(modelContainer: container)
    }

    /// Inserts a show with `episodes` cached and the first `watched` of them logged.
    @discardableResult
    func insertShow(id: Int, episodes: [EpisodeInfo], watched: Int, status: ListStatus, showStatus: ShowStatus = .returning) throws -> Title {
        let title = Title(tmdbId: id, kind: .show, name: "Show \(id)", status: status)
        title.showStatusRaw = showStatus.rawValue
        title.setSeasons(Fixtures.seasons(from: episodes))
        context.insert(title)
        for episode in episodes.prefix(watched) {
            let event = WatchEvent(watchedAt: now, season: episode.season, episode: episode.number, tmdbEpisodeId: episode.tmdbId)
            context.insert(event)
            event.title = title
        }
        try context.save()
        return title
    }

    func fetchTitle(_ id: Int) throws -> Title {
        let fresh = ModelContext(container)
        return try #require(try TitleRepository.find(tmdbId: id, kind: .show, in: fresh))
    }

    // MARK: Status after refresh

    @Test func newEpisodeMovesCaughtUpToWatching() async throws {
        let episodes = Fixtures.season(1, count: 2)
        try insertShow(id: 1, episodes: episodes, watched: 2, status: .caughtUp)
        try client.update { $0.shows[1] = try TMDBBuilder.show(id: 1, episodes: episodes + [Fixtures.episode(1, 3)]) }

        let report = await refresher().refreshDue(client: client, now: now, today: Fixtures.today)

        #expect(report == RefreshReport(refreshed: 1, failed: 0))
        let title = try fetchTitle(1)
        #expect(title.allEpisodes.count == 3)
        #expect(title.status == .watching)
        #expect(title.lastRefreshedAt == now)
    }

    @Test func showEndingCompletesCaughtUpShow() async throws {
        let episodes = Fixtures.season(1, count: 2)
        try insertShow(id: 2, episodes: episodes, watched: 2, status: .caughtUp)
        try client.update { $0.shows[2] = try TMDBBuilder.show(id: 2, status: "Ended", episodes: episodes) }

        _ = await refresher().refreshDue(client: client, now: now, today: Fixtures.today)

        #expect(try fetchTitle(2).status == .completed)
    }

    @Test func pausedShowIsUntouched() async throws {
        let episodes = Fixtures.season(1, count: 2)
        try insertShow(id: 3, episodes: episodes, watched: 2, status: .onHold)
        try client.update { $0.shows[3] = try TMDBBuilder.show(id: 3, episodes: episodes + [Fixtures.episode(1, 3)]) }

        _ = await refresher().refreshDue(client: client, now: now, today: Fixtures.today)

        let title = try fetchTitle(3)
        #expect(title.allEpisodes.count == 3)
        #expect(title.status == .onHold)
    }

    @Test func failedRefreshKeepsCache() async throws {
        let episodes = Fixtures.season(1, count: 2)
        try insertShow(id: 4, episodes: episodes, watched: 1, status: .watching)
        client.update { $0.failing = true }

        let report = await refresher().refreshDue(client: client, now: now, today: Fixtures.today)

        #expect(report == RefreshReport(refreshed: 0, failed: 1))
        let title = try fetchTitle(4)
        #expect(title.allEpisodes.count == 2)
        #expect(title.lastRefreshedAt == nil)
        #expect(title.eventList.count == 1)
    }

    // MARK: Selection

    @Test func selectionSkipsRecentlyRefreshedEndedShowsAndMovies() throws {
        let ended = Title(tmdbId: 5, kind: .show)
        ended.showStatusRaw = ShowStatus.ended.rawValue
        ended.setSeasons(Fixtures.seasons(from: Fixtures.season(1, count: 1)))
        ended.lastRefreshedAt = now.addingTimeInterval(-24 * 60 * 60)
        #expect(!MetadataRefresher.isDue(ended, now: now))

        ended.lastRefreshedAt = now.addingTimeInterval(-8 * 24 * 60 * 60)
        #expect(MetadataRefresher.isDue(ended, now: now))

        let returning = Title(tmdbId: 6, kind: .show)
        returning.showStatusRaw = ShowStatus.returning.rawValue
        returning.setSeasons(Fixtures.seasons(from: Fixtures.season(1, count: 1)))
        returning.lastRefreshedAt = now
        #expect(MetadataRefresher.isDue(returning, now: now))

        #expect(!MetadataRefresher.isDue(Title(tmdbId: 7, kind: .movie), now: now))
    }

    // MARK: Refresh never loses watch history

    @Test func renumberedEpisodeKeepsItsEvents() async throws {
        // Watched S1E13 (TMDB id 1013); TMDB later moves it to S2E1.
        let original = Fixtures.season(1, count: 13)
        try insertShow(id: 8, episodes: original, watched: 13, status: .caughtUp)
        let moved = EpisodeInfo(tmdbId: 1013, season: 2, number: 1, name: "Moved", airDate: Fixtures.past)
        try client.update { $0.shows[8] = try TMDBBuilder.show(id: 8, episodes: Array(original.prefix(12)) + [moved]) }

        _ = await refresher().refresh([TitleKey(tmdbId: 8, kind: .show)], client: client, now: now, today: Fixtures.today)

        let title = try fetchTitle(8)
        let event = try #require(title.eventList.first { $0.tmdbEpisodeId == 1013 })
        #expect(event.season == 2)
        #expect(event.episode == 1)
        #expect(title.progress(today: Fixtures.today).isWatched(moved))
        #expect(title.status == .caughtUp)
    }

    @Test func removedEpisodeEventIsKept() async throws {
        let original = Fixtures.season(1, count: 3)
        try insertShow(id: 9, episodes: original, watched: 3, status: .caughtUp)
        try client.update { $0.shows[9] = try TMDBBuilder.show(id: 9, episodes: Array(original.prefix(2))) }

        _ = await refresher().refresh([TitleKey(tmdbId: 9, kind: .show)], client: client, now: now, today: Fixtures.today)

        let title = try fetchTitle(9)
        #expect(title.eventList.count == 3)
        #expect(title.progress(today: Fixtures.today).orphanCount == 1)
    }

    // MARK: Provider data

    func providers(_ region: String, _ names: [(Int, String)], fetchedAt: Date? = nil) -> WatchProviderData {
        WatchProviderData(
            region: region,
            fetchedAt: fetchedAt ?? now,
            providers: names.enumerated().map { ProviderInfo(id: $1.0, name: $1.1, logoPath: nil, displayPriority: $0) },
            link: "https://www.themoviedb.org/watch"
        )
    }

    func fetch(_ key: TitleKey) throws -> Title {
        try #require(try TitleRepository.find(tmdbId: key.tmdbId, kind: key.kind, in: ModelContext(container)))
    }

    @Test func scheduledRefreshFetchesProvidersForMovies() async throws {
        let key = TitleKey(tmdbId: 50, kind: .movie)
        context.insert(Title(tmdbId: 50, kind: .movie, name: "Movie"))
        try context.save()
        client.update { $0.providers[key] = ["US": providers("US", [(8, "Netflix")])] }

        _ = await refresher().refreshDue(client: client, region: "US", now: now, today: Fixtures.today)

        let data = try #require(try fetch(key).watchProviders)
        #expect(data.region == "US")
        #expect(data.providers.map(\.id) == [8])
        #expect(data.fetchedAt == now)
    }

    @Test func endedShowsGetProvidersWithoutMetadataRefresh() async throws {
        let ended = try insertShow(id: 51, episodes: Fixtures.season(1, count: 1), watched: 0, status: .completed, showStatus: .ended)
        ended.lastRefreshedAt = now
        try context.save()
        let key = TitleKey(tmdbId: 51, kind: .show)
        client.update { $0.providers[key] = ["US": providers("US", [(283, "Crunchyroll")])] }

        let report = await refresher().refreshDue(client: client, region: "US", now: now, today: Fixtures.today)

        #expect(report == RefreshReport())
        #expect(client.requestCount == 0)
        #expect(try fetch(key).watchProviders?.providers.map(\.id) == [283])
    }

    @Test func failedProviderFetchKeepsCacheAndMetadataSucceeds() async throws {
        let episodes = Fixtures.season(1, count: 1)
        let title = try insertShow(id: 52, episodes: episodes, watched: 0, status: .watching)
        let cached = providers("US", [(8, "Netflix")], fetchedAt: now.addingTimeInterval(-2 * 24 * 60 * 60))
        title.setWatchProviders(cached)
        try context.save()
        try client.update {
            $0.shows[52] = try TMDBBuilder.show(id: 52, episodes: episodes)
            $0.providersFailing = true
        }

        let report = await refresher().refreshDue(client: client, region: "US", now: now, today: Fixtures.today)

        #expect(report == RefreshReport(refreshed: 1, failed: 0))
        #expect(try fetchTitle(52).watchProviders == cached)
    }

    @Test func providerDueRules() {
        let title = Title(tmdbId: 53, kind: .movie)
        #expect(MetadataRefresher.isProviderDue(title, region: "US", now: now))

        title.setWatchProviders(providers("US", [], fetchedAt: now.addingTimeInterval(-60)))
        #expect(!MetadataRefresher.isProviderDue(title, region: "US", now: now))
        #expect(MetadataRefresher.isProviderDue(title, region: "GB", now: now))

        title.setWatchProviders(providers("US", [], fetchedAt: now.addingTimeInterval(-24 * 60 * 60)))
        #expect(MetadataRefresher.isProviderDue(title, region: "US", now: now))

        title.providerDataJSON = Data("not json".utf8)
        #expect(MetadataRefresher.isProviderDue(title, region: "US", now: now))
    }

    @Test func regionChangeRefetchesEveryTitle() async throws {
        let movie = TitleKey(tmdbId: 54, kind: .movie)
        let show = TitleKey(tmdbId: 55, kind: .show)
        for key in [movie, show] {
            let title = Title(tmdbId: key.tmdbId, kind: key.kind)
            title.setWatchProviders(providers("US", [(8, "Netflix")]))
            context.insert(title)
        }
        try context.save()
        client.update {
            $0.providers[movie] = ["GB": providers("GB", [(39, "Now TV")])]
            $0.providers[show] = ["GB": providers("GB", [(8, "Netflix")])]
        }

        // Fresh US data is not due in US...
        #expect(await refresher().refreshDueProviders(client: client, region: "US", now: now) == RefreshReport())
        // ...but every title is due once the region is GB.
        let report = await refresher().refreshDueProviders(client: client, region: "GB", now: now)

        #expect(report == RefreshReport(refreshed: 2, failed: 0))
        #expect(try fetch(movie).watchProviders?.region == "GB")
        #expect(try fetch(movie).watchProviders?.providers.map(\.id) == [39])
    }

    @Test func supersededRegionResultsAreDropped() async throws {
        let key = TitleKey(tmdbId: 56, kind: .movie)
        let title = Title(tmdbId: 56, kind: .movie)
        let us = providers("US", [(8, "Netflix")])
        title.setWatchProviders(us)
        context.insert(title)
        try context.save()
        let gated = GatedProviderClient(gatedRegion: "GB")
        let refresher = refresher()

        // US → GB starts a GB fetch that stalls...
        let toGB = Task { await refresher.refreshDueProviders(client: gated, region: "GB", now: now) }
        await gated.waitUntilGatedFetchStarts()
        // ...then GB → US: US data is fresh, so nothing is due, but US becomes current.
        #expect(await refresher.refreshDueProviders(client: gated, region: "US", now: now) == RefreshReport())
        gated.open()

        #expect(await toGB.value == RefreshReport())
        #expect(try fetch(key).watchProviders == us)
    }

    @Test func atMostFourRequestsInFlight() async throws {
        let probe = ConcurrencyProbeClient()
        for id in 100..<110 {
            try insertShow(id: id, episodes: Fixtures.season(1, count: 1), watched: 0, status: .watching)
        }
        let report = await refresher().refreshDue(client: probe, now: now, today: Fixtures.today)
        #expect(report.refreshed == 10)
        #expect(probe.peak == MetadataRefresher.maxConcurrentRequests)
    }
}

/// Records the peak number of overlapping show requests.
nonisolated final class ConcurrencyProbeClient: TMDBClient, Sendable {
    private let counts = Mutex((current: 0, peak: 0))

    var peak: Int { counts.withLock { $0.peak } }

    func search(_ query: String) async throws -> [TMDBSearchResult] { [] }
    func movie(id: Int) async throws -> TMDBMovie { throw TMDBError.httpStatus(404) }
    func discoverAnimeTV(season: AnimeSeason, page: Int) async throws -> TMDBDiscoverResponse { throw TMDBError.httpStatus(404) }

    func show(id: Int) async throws -> TMDBShowDetails {
        counts.withLock { $0.current += 1; $0.peak = max($0.peak, $0.current) }
        try await Task.sleep(for: .milliseconds(50))
        counts.withLock { $0.current -= 1 }
        return try TMDBBuilder.show(id: id, episodes: Fixtures.season(1, count: 1))
    }

    func watchProviders(for key: TitleKey, region: String) async throws -> WatchProviderData {
        WatchProviderData(region: region, fetchedAt: .now, providers: [], link: nil)
    }

    func providerCatalog(region: String) async throws -> [ProviderInfo] { [] }
}

/// Answers every provider request with one Netflix entry, except that requests for
/// `gatedRegion` wait until `open()` is called.
nonisolated final class GatedProviderClient: TMDBClient, Sendable {
    let gatedRegion: String
    private let state = Mutex((started: false, opened: false))

    init(gatedRegion: String) {
        self.gatedRegion = gatedRegion
    }

    func open() { state.withLock { $0.opened = true } }

    func waitUntilGatedFetchStarts() async {
        while !state.withLock({ $0.started }) { await Task.yield() }
    }

    func search(_ query: String) async throws -> [TMDBSearchResult] { [] }
    func movie(id: Int) async throws -> TMDBMovie { throw TMDBError.httpStatus(404) }
    func show(id: Int) async throws -> TMDBShowDetails { throw TMDBError.httpStatus(404) }
    func discoverAnimeTV(season: AnimeSeason, page: Int) async throws -> TMDBDiscoverResponse { throw TMDBError.httpStatus(404) }
    func providerCatalog(region: String) async throws -> [ProviderInfo] { [] }

    func watchProviders(for key: TitleKey, region: String) async throws -> WatchProviderData {
        if region == gatedRegion {
            state.withLock { $0.started = true }
            while !state.withLock({ $0.opened }) { try await Task.sleep(for: .milliseconds(5)) }
        }
        let netflix = ProviderInfo(id: 8, name: "Netflix", logoPath: nil, displayPriority: 0)
        return WatchProviderData(region: region, fetchedAt: .now, providers: [netflix], link: nil)
    }
}
