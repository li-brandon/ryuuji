import Foundation

/// The version 1 interchange format shared with Ryuuji Web. Only library fields are exported.
nonisolated enum LibraryExporter {
    static func exportData(titles: [Title], exportedAt: Date) throws -> Data {
        let dates = ISO8601DateFormatter()
        dates.timeZone = TimeZone(secondsFromGMT: 0)
        var seenTitles = Set<TitleKey>()
        var seenEvents = Set<UUID>()
        let sorted = titles.sorted {
            ($0.kind.rawValue, $0.tmdbId) < ($1.kind.rawValue, $1.tmdbId)
        }
        let records: [[String: Any]] = sorted.compactMap { title in
            guard seenTitles.insert(TitleKey(title)).inserted else { return nil }
            let events: [[String: Any]] = title.eventList.sorted {
                ($0.watchedAt, $0.uid.uuidString) < ($1.watchedAt, $1.uid.uuidString)
            }.compactMap { event in
                guard seenEvents.insert(event.uid).inserted else { return nil }
                return [
                    "uid": event.uid.uuidString.lowercased(),
                    "watchedAt": dates.string(from: event.watchedAt),
                    "season": nullable(event.season),
                    "episode": nullable(event.episode),
                    "tmdbEpisodeId": nullable(event.tmdbEpisodeId),
                    "batchId": nullable(event.batchId?.uuidString.lowercased())
                ]
            }
            return [
                "tmdbId": title.tmdbId,
                "kind": title.kind.rawValue,
                "name": title.name,
                "originalName": title.originalName,
                "overview": title.overview,
                "posterPath": nullable(title.posterPath),
                "releaseDate": nullable(title.releaseDate),
                "genres": title.genres,
                "originCountries": title.originCountries,
                "originalLanguage": title.originalLanguage,
                "runtime": nullable(title.runtime),
                "isAnime": title.isAnime,
                "showStatus": nullable(title.showStatusRaw.map { ShowStatus(tmdb: $0).rawValue }),
                "episodes": nullable(EpisodeMetadata.decode(title.episodesData).map(episodes)),
                "metadataRevision": title.metadataRevision,
                "lastRefreshedAt": nullable(title.lastRefreshedAt.map { dates.string(from: $0) }),
                "providerData": nullable(WatchProviderData.decode(title.providerDataJSON).map { providers($0, dates: dates) }),
                "status": title.status.rawValue,
                "score": nullable(title.score),
                "notes": title.notes,
                "addedAt": dates.string(from: title.addedAt),
                "watchEvents": events
            ]
        }
        return try JSONSerialization.data(withJSONObject: [
            "format": "ryuuji-library",
            "schemaVersion": 1,
            "exportedAt": dates.string(from: exportedAt),
            "titles": records
        ], options: [.prettyPrinted, .sortedKeys])
    }

    private static func nullable<T>(_ value: T?) -> Any {
        if let value { return value }
        return NSNull()
    }

    private static func episodes(_ metadata: EpisodeMetadata) -> [String: Any] {
        [
            "schemaVersion": metadata.schemaVersion,
            "seasons": metadata.seasons.map { season -> [String: Any] in
                [
                    "number": season.number,
                    "name": season.name,
                    "episodes": season.episodes.map { episode -> [String: Any] in
                        [
                            "tmdbId": episode.tmdbId,
                            "season": episode.season,
                            "number": episode.number,
                            "name": episode.name,
                            "airDate": nullable(episode.airDate),
                            "runtime": nullable(episode.runtime)
                        ]
                    }
                ]
            }
        ]
    }

    private static func providers(_ data: WatchProviderData, dates: ISO8601DateFormatter) -> [String: Any] {
        [
            "region": data.region,
            "fetchedAt": dates.string(from: data.fetchedAt),
            "providers": data.providers.map { provider -> [String: Any] in
                [
                    "id": provider.id,
                    "name": provider.name,
                    "logoPath": nullable(provider.logoPath),
                    "displayPriority": provider.displayPriority
                ]
            },
            // The macOS cache currently stores subscription providers only.
            "rent": [Any](),
            "buy": [Any](),
            "link": nullable(data.link)
        ]
    }
}
