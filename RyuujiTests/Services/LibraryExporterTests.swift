import Foundation
import SwiftData
import Testing
@testable import Ryuuji

struct LibraryExporterTests {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let titleKeys: Set<String> = [
        "tmdbId", "kind", "name", "originalName", "overview", "posterPath", "releaseDate",
        "genres", "originCountries", "originalLanguage", "runtime", "isAnime", "showStatus",
        "episodes", "metadataRevision", "lastRefreshedAt", "providerData", "status", "score",
        "notes", "addedAt", "watchEvents"
    ]
    private let eventKeys: Set<String> = ["uid", "watchedAt", "season", "episode", "tmdbEpisodeId", "batchId"]

    private func object(_ value: Any?) throws -> [String: Any] {
        try #require(value as? [String: Any])
    }

    private func array(_ value: Any?) throws -> [[String: Any]] {
        try #require(value as? [[String: Any]])
    }

    private func checkDate(_ value: Any?) throws {
        let string = try #require(value as? String)
        #expect(string.hasSuffix("Z"))
        #expect(ISO8601DateFormatter().date(from: string) != nil)
    }

    private func checkNoSecrets(_ value: Any) {
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary {
                #expect(!key.lowercased().contains("token"))
                #expect(!key.lowercased().contains("secret"))
                checkNoSecrets(child)
            }
        } else if let array = value as? [Any] {
            for child in array { checkNoSecrets(child) }
        }
    }

    @Test func exportMatchesLibraryFixture() throws {
        let container = try RyuujiStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let dates = ISO8601DateFormatter()
        func date(_ value: String) throws -> Date {
            try #require(dates.date(from: value))
        }

        let movie = Title(tmdbId: 129, kind: .movie, name: "Spirited Away", status: .completed,
                          addedAt: try date("2026-10-20T08:00:00Z"))
        movie.originalName = "千と千尋の神隠し"
        movie.overview = ""
        movie.releaseDate = "2001-07-20"
        movie.genres = ["Animation", "Family", "Fantasy"]
        movie.originCountries = ["JP"]
        movie.originalLanguage = "ja"
        movie.runtime = 125
        movie.isAnime = true
        movie.score = 10
        movie.notes = "Rewatch with subs."

        let show = Title(tmdbId: 1396, kind: .show, name: "Breaking Bad", status: .watching,
                         addedAt: try date("2026-10-01T20:15:00Z"))
        show.originalName = "Breaking Bad"
        show.overview = "A chemistry teacher turns to cooking meth."
        show.posterPath = "/ggFHVNu6YYI5L9pCfOacjizRGt.jpg"
        show.releaseDate = "2008-01-20"
        show.genres = ["Drama", "Crime"]
        show.originCountries = ["US"]
        show.originalLanguage = "en"
        show.showStatusRaw = ShowStatus.ended.rawValue
        show.setSeasons([SeasonInfo(number: 1, name: "Season 1", episodes: [
            EpisodeInfo(tmdbId: 62085, season: 1, number: 1, name: "Pilot", airDate: "2008-01-20", runtime: 58),
            EpisodeInfo(tmdbId: 62086, season: 1, number: 2, name: "Cat's in the Bag...", airDate: "2008-01-27", runtime: 48),
            EpisodeInfo(tmdbId: 62087, season: 1, number: 3, name: "...And the Bag's in the River", airDate: "2008-02-10", runtime: nil)
        ])])
        show.metadataRevision = 4
        show.lastRefreshedAt = try date("2026-10-27T18:00:00Z")
        show.setWatchProviders(WatchProviderData(
            region: "US", fetchedAt: try date("2026-10-27T18:00:00Z"), providers: [
                ProviderInfo(id: 8, name: "Netflix", logoPath: "/netflix.jpg", displayPriority: 1),
                ProviderInfo(id: 1899, name: "Max", logoPath: nil, displayPriority: 2)
            ], link: "https://www.themoviedb.org/tv/1396/watch?locale=US"
        ))

        let anime = Title(tmdbId: 37854, kind: .show, name: "One Piece", status: .planToWatch,
                          addedAt: try date("2026-10-25T12:00:00Z"))
        anime.originalName = "ワンピース"
        anime.overview = ""
        anime.releaseDate = "1999-10-20"
        anime.genres = ["Animation"]
        anime.originCountries = ["JP"]
        anime.originalLanguage = "ja"
        anime.isAnime = true
        anime.showStatusRaw = ShowStatus.returning.rawValue
        anime.metadataRevision = 1

        let titles = [movie, show, anime]
        for title in titles { context.insert(title) }
        let movieEvent = WatchEvent(
            uid: try #require(UUID(uuidString: "9b2e6f1a-4c3d-4e5f-8a7b-1c2d3e4f5a6b")),
            watchedAt: try date("2026-10-21T02:10:00Z")
        )
        context.insert(movieEvent)
        movieEvent.title = movie
        let batch = try #require(UUID(uuidString: "7d4e2b1c-0a9f-4e8d-b7c6-5a4b3c2d1e0f"))
        let firstEpisode = WatchEvent(
            uid: try #require(UUID(uuidString: "3f1c2a9e-8b7d-4c6e-9a51-2d0f4e6b7c81")),
            watchedAt: try date("2026-10-02T21:00:00Z"),
            season: 1, episode: 1, tmdbEpisodeId: 62085, batchId: batch
        )
        let secondEpisode = WatchEvent(
            uid: try #require(UUID(uuidString: "5a6b7c8d-9e0f-4a1b-8c2d-3e4f5a6b7c8d")),
            watchedAt: try date("2026-10-02T21:00:00Z"),
            season: 1, episode: 2, tmdbEpisodeId: 62086, batchId: batch
        )
        for event in [firstEpisode, secondEpisode] {
            context.insert(event)
            event.title = show
        }
        try context.save()

        let data = try LibraryExporter.exportData(titles: titles, exportedAt: date("2026-10-28T09:30:00Z"))
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/ryuuji-library-export.json")
        let fixture = try Data(contentsOf: fixtureURL)
        let exported = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let expected = try #require(JSONSerialization.jsonObject(with: fixture) as? NSDictionary)
        #expect(exported.isEqual(expected))
    }

    @Test func exportsExactWebSchema() throws {
        let container = try RyuujiStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let show = Title(tmdbId: 20, kind: .show, name: "Show", status: .watching, addedAt: now)
        show.originalName = "Original"
        show.overview = "Overview"
        show.posterPath = "/poster.jpg"
        show.releaseDate = "2026-01-01"
        show.genres = ["Drama"]
        show.originCountries = ["JP"]
        show.originalLanguage = "ja"
        show.isAnime = true
        show.showStatusRaw = ShowStatus.ended.rawValue
        show.score = 9
        show.notes = "Notes"
        show.lastRefreshedAt = now
        show.setSeasons([SeasonInfo(number: 1, name: "Season 1", episodes: [
            EpisodeInfo(tmdbId: 201, season: 1, number: 1, name: "Pilot", airDate: "2026-01-01", runtime: 24),
            EpisodeInfo(tmdbId: 202, season: 1, number: 2, name: "Next", airDate: nil, runtime: nil)
        ])])
        show.setWatchProviders(WatchProviderData(region: "US", fetchedAt: now, providers: [
            ProviderInfo(id: 8, name: "Netflix", logoPath: "/logo.jpg", displayPriority: 1),
            ProviderInfo(id: 9, name: "Other", logoPath: nil, displayPriority: 2)
        ], link: nil))
        let batch = UUID()
        let early = WatchEvent(watchedAt: now.addingTimeInterval(-60), season: 1, episode: 1, tmdbEpisodeId: 201, batchId: batch)
        let late = WatchEvent(watchedAt: now, season: 1, episode: 2, tmdbEpisodeId: 202)
        let tied = WatchEvent(watchedAt: now, season: 1, episode: 2)
        context.insert(show)
        for event in [late, tied, early] {
            context.insert(event)
            event.title = show
        }
        let movie = Title(tmdbId: 10, kind: .movie, name: "Movie", addedAt: now)
        context.insert(movie)
        try context.save()

        let data = try LibraryExporter.exportData(titles: [show, movie], exportedAt: now)
        #expect(data == (try LibraryExporter.exportData(titles: [movie, show], exportedAt: now)))
        let root = try object(JSONSerialization.jsonObject(with: data))
        #expect(Set(root.keys) == ["format", "schemaVersion", "exportedAt", "titles"])
        #expect(root["format"] as? String == "ryuuji-library")
        #expect(root["schemaVersion"] as? Int == 1)
        try checkDate(root["exportedAt"])
        let titles = try array(root["titles"])
        #expect(titles.count == 2)
        #expect(titles.compactMap { $0["kind"] as? String } == ["movie", "show"])
        #expect(titles.compactMap { $0["tmdbId"] as? Int } == [10, 20])
        for title in titles {
            #expect(Set(title.keys) == titleKeys)
            #expect(Kind(rawValue: try #require(title["kind"] as? String)) != nil)
            #expect(ListStatus(rawValue: try #require(title["status"] as? String)) != nil)
            try checkDate(title["addedAt"])
        }
        let exportedMovie = try #require(titles.first)
        for key in ["posterPath", "releaseDate", "runtime", "showStatus", "episodes", "lastRefreshedAt", "providerData", "score"] {
            #expect(exportedMovie[key] is NSNull)
        }
        #expect(try array(exportedMovie["watchEvents"]).isEmpty)
        let exportedShow = try #require(titles.last)
        #expect(ShowStatus(rawValue: try #require(exportedShow["showStatus"] as? String)) == .ended)
        try checkDate(exportedShow["lastRefreshedAt"])
        let metadata = try object(exportedShow["episodes"])
        #expect(Set(metadata.keys) == ["schemaVersion", "seasons"])
        #expect(metadata["schemaVersion"] as? Int == 1)
        let seasons = try array(metadata["seasons"])
        #expect(seasons.count == 1)
        for season in seasons {
            #expect(Set(season.keys) == ["number", "name", "episodes"])
            for episode in try array(season["episodes"]) {
                #expect(Set(episode.keys) == ["tmdbId", "season", "number", "name", "airDate", "runtime"])
            }
            let episodes = try array(season["episodes"])
            #expect(episodes.first?["airDate"] as? String == "2026-01-01")
            #expect(episodes.last?["airDate"] is NSNull)
            #expect(episodes.last?["runtime"] is NSNull)
        }
        let providers = try object(exportedShow["providerData"])
        #expect(Set(providers.keys) == ["region", "fetchedAt", "providers", "rent", "buy", "link"])
        try checkDate(providers["fetchedAt"])
        #expect(providers["region"] as? String == "US")
        #expect(providers["link"] is NSNull)
        #expect(try array(providers["rent"]).isEmpty)
        #expect(try array(providers["buy"]).isEmpty)
        for provider in try array(providers["providers"]) {
            #expect(Set(provider.keys) == ["id", "name", "logoPath", "displayPriority"])
        }
        let events = try array(exportedShow["watchEvents"])
        #expect(events.count == 3)
        let ids = events.compactMap { $0["uid"] as? String }
        #expect(Set(ids).count == events.count)
        #expect(ids.first == early.uid.uuidString.lowercased())
        #expect(Array(ids.dropFirst()) == [late.uid, tied.uid].map { $0.uuidString.lowercased() }.sorted())
        #expect(events.first?["batchId"] as? String == batch.uuidString.lowercased())
        for event in events {
            #expect(Set(event.keys) == eventKeys)
            let uid = try #require(event["uid"] as? String)
            #expect(UUID(uuidString: uid) != nil)
            #expect(uid == uid.lowercased())
            try checkDate(event["watchedAt"])
        }
        checkNoSecrets(root)
    }

    @Test func skipsDuplicateTitlesAndGlobalEventUIDsAndNullsUnreadableCaches() throws {
        let container = try RyuujiStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let movie = Title(tmdbId: 1, kind: .movie, addedAt: now)
        let duplicate = Title(tmdbId: 1, kind: .movie, addedAt: now)
        let show = Title(tmdbId: 1, kind: .show, addedAt: now)
        movie.episodesData = Data("invalid".utf8)
        movie.providerDataJSON = Data("{}".utf8)
        let uid = UUID()
        for title in [movie, show] {
            context.insert(title)
            let event = WatchEvent(uid: uid, watchedAt: now)
            context.insert(event)
            event.title = title
        }
        context.insert(duplicate)
        try context.save()
        let data = try LibraryExporter.exportData(titles: [movie, show, duplicate, movie], exportedAt: now)
        let root = try object(JSONSerialization.jsonObject(with: data))
        let titles = try array(root["titles"])
        #expect(titles.count == 2)
        let events = try titles.flatMap { try array($0["watchEvents"]) }
        #expect(events.count == 1)
        #expect(Set(events.compactMap { $0["uid"] as? String }).count == 1)
        for title in titles {
            #expect(title["episodes"] is NSNull)
            #expect(title["providerData"] is NSNull)
        }
    }

    @Test func ordersTitlesByKindThenTMDBIDAndExportsEmptyLibraries() throws {
        let titles = [
            Title(tmdbId: 2, kind: .show, addedAt: now),
            Title(tmdbId: 3, kind: .movie, addedAt: now),
            Title(tmdbId: 1, kind: .show, addedAt: now),
            Title(tmdbId: 2, kind: .movie, addedAt: now)
        ]
        let data = try LibraryExporter.exportData(titles: titles, exportedAt: now)
        let root = try object(JSONSerialization.jsonObject(with: data))
        let records = try array(root["titles"])
        #expect(records.compactMap { $0["kind"] as? String } == ["movie", "movie", "show", "show"])
        #expect(records.compactMap { $0["tmdbId"] as? Int } == [2, 3, 1, 2])

        let empty = try LibraryExporter.exportData(titles: [], exportedAt: now)
        let emptyRoot = try object(JSONSerialization.jsonObject(with: empty))
        #expect(try array(emptyRoot["titles"]).isEmpty)
    }
}
