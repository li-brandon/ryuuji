import Foundation
import os

nonisolated struct LibraryExport {
    let data: Data
    let unreadableEpisodeCaches: Int
    let unreadableProviderCaches: Int
    let titleCount: Int
    let eventCount: Int
    let mergedDuplicateTitles: Int
    let conflicts: [LibraryExportConflict]
}

nonisolated struct LibraryExportConflict: Equatable {
    nonisolated enum Field: String {
        case score
        case status
    }

    let titleName: String
    let tmdbId: Int
    let kind: Kind
    let field: Field
    let keptValue: String
    let otherValues: [String]
}

nonisolated enum LibraryExportError: LocalizedError, Equatable {
    case conflictingEventUIDs([UUID])

    var errorDescription: String? {
        switch self {
        case .conflictingEventUIDs(let uids):
            return "Conflicting watch events share these UIDs: "
                + uids.map { $0.uuidString.lowercased() }.joined(separator: ", ")
        }
    }
}

/// The version 1 interchange format shared with Ryuuji Web. Only library fields are exported.
nonisolated enum LibraryExporter {
    private static let logger = Logger(subsystem: "moe.ryuuji.Ryuuji", category: "library-export")

    /// Merges titles sharing a TMDB ID and kind without changing the stored library.
    /// The survivor supplies metadata: earliest addedAt (Title has no createdAt), then
    /// smallest lowercased event UID (titles without events last), then name, then notes, then remaining exported metadata.
    /// All events are merged by UID; conflicting payloads fail the export. Non-empty notes
    /// are joined with trimmed duplicates removed. Score and non-default status keep the first
    /// set value in survivor order; differing values are reported without recomputing status.
    static func exportData(titles: [Title], exportedAt: Date) throws -> LibraryExport {
        let dates = ISO8601DateFormatter()
        dates.timeZone = TimeZone(secondsFromGMT: 0)
        var seenEvents: [UUID: WatchEvent] = [:]
        var conflicts = Set<UUID>()
        var fieldConflicts: [LibraryExportConflict] = []
        var unreadableEpisodeCaches = 0
        var unreadableProviderCaches = 0
        var eventCount = 0
        let groups = Dictionary(grouping: titles, by: TitleKey.init)
        let sortedGroups = groups.values.sorted {
            ($0[0].kind.rawValue, $0[0].tmdbId) < ($1[0].kind.rawValue, $1[0].tmdbId)
        }
        let records: [[String: Any]] = sortedGroups.map { group in
            let ordered = group.sorted(by: survivorOrder)
            let title = ordered[0]
            let metadata = firstDecodableCache(ordered, data: { $0.episodesData },
                                               decode: EpisodeMetadata.decode,
                                               unreadable: &unreadableEpisodeCaches)
            let providerData = firstDecodableCache(ordered, data: { $0.providerDataJSON },
                                                   decode: WatchProviderData.decode,
                                                   unreadable: &unreadableProviderCaches)
            var seenNotes = Set<String>()
            let notes = ordered.compactMap { copy -> String? in
                let trimmed = copy.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, seenNotes.insert(trimmed).inserted else { return nil }
                return copy.notes
            }.joined(separator: "\n\n---\n\n")
            let scores = unique(ordered.compactMap { $0.score })
            let statuses = unique(ordered.map { $0.status }.filter { $0 != .planToWatch })
            if let kept = scores.first, scores.count > 1 {
                fieldConflicts.append(LibraryExportConflict(
                    titleName: title.name, tmdbId: title.tmdbId, kind: title.kind, field: .score,
                    keptValue: String(kept), otherValues: scores.dropFirst().map { String($0) }))
            }
            if let kept = statuses.first, statuses.count > 1 {
                fieldConflicts.append(LibraryExportConflict(
                    titleName: title.name, tmdbId: title.tmdbId, kind: title.kind, field: .status,
                    keptValue: kept.rawValue, otherValues: statuses.dropFirst().map { $0.rawValue }))
            }
            let events: [[String: Any]] = ordered.flatMap { $0.eventList }.sorted {
                ($0.watchedAt, $0.uid.uuidString) < ($1.watchedAt, $1.uid.uuidString)
            }.compactMap { event in
                if let previous = seenEvents[event.uid] {
                    if !identical(previous, event) { conflicts.insert(event.uid) }
                    return nil
                }
                seenEvents[event.uid] = event
                eventCount += 1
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
                "episodes": nullable(metadata.map(episodes)),
                "metadataRevision": title.metadataRevision,
                "lastRefreshedAt": nullable(title.lastRefreshedAt.map { dates.string(from: $0) }),
                "providerData": nullable(providerData.map { providers($0, dates: dates) }),
                "status": (statuses.first ?? .planToWatch).rawValue,
                "score": nullable(scores.first),
                "notes": notes,
                "addedAt": dates.string(from: title.addedAt),
                "watchEvents": events
            ]
        }
        guard conflicts.isEmpty else {
            throw LibraryExportError.conflictingEventUIDs(conflicts.sorted {
                $0.uuidString.lowercased() < $1.uuidString.lowercased()
            })
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "format": "ryuuji-library",
            "schemaVersion": 1,
            "exportedAt": dates.string(from: exportedAt),
            "titles": records
        ], options: [.prettyPrinted, .sortedKeys])
        return LibraryExport(data: data, unreadableEpisodeCaches: unreadableEpisodeCaches,
                             unreadableProviderCaches: unreadableProviderCaches,
                             titleCount: records.count, eventCount: eventCount,
                             mergedDuplicateTitles: titles.count - records.count,
                             conflicts: fieldConflicts)
    }

    private static func unique<T: Equatable>(_ values: [T]) -> [T] {
        values.reduce(into: []) { result, value in
            if !result.contains(value) { result.append(value) }
        }
    }

    /// Counts non-empty failures encountered before the first success, even when fallback
    /// succeeds. Repeated references to the same stored copy count only once.
    private static func firstDecodableCache<T>(
        _ titles: [Title], data: (Title) -> Data, decode: (Data) -> T?, unreadable: inout Int
    ) -> T? {
        var seen = Set<ObjectIdentifier>()
        for title in titles where seen.insert(ObjectIdentifier(title)).inserted {
            let cache = data(title)
            guard !cache.isEmpty else { continue }
            if let decoded = decode(cache) { return decoded }
            unreadable += 1
            logger.warning("Unreadable cache for \(title.kind.rawValue, privacy: .public) \(title.tmdbId)")
        }
        return nil
    }

    private static func survivorOrder(_ lhs: Title, _ rhs: Title) -> Bool {
        if lhs.addedAt != rhs.addedAt { return lhs.addedAt < rhs.addedAt }
        let leftUID = lhs.eventList.map { $0.uid.uuidString.lowercased() }.min()
        let rightUID = rhs.eventList.map { $0.uid.uuidString.lowercased() }.min()
        if leftUID != rightUID {
            if let leftUID, let rightUID { return leftUID < rightUID }
            return leftUID != nil
        }
        if lhs.name != rhs.name { return lhs.name < rhs.name }
        if lhs.notes != rhs.notes { return lhs.notes < rhs.notes }
        return tieBreakData(lhs).lexicographicallyPrecedes(tieBreakData(rhs))
    }

    private static func tieBreakData(_ title: Title) -> Data {
        let fields: [String: Any] = [
            "originalName": title.originalName, "overview": title.overview,
            "posterPath": nullable(title.posterPath), "releaseDate": nullable(title.releaseDate),
            "genres": title.genres, "originCountries": title.originCountries,
            "originalLanguage": title.originalLanguage, "runtime": nullable(title.runtime),
            "isAnime": title.isAnime, "showStatus": nullable(title.showStatusRaw),
            "episodes": title.episodesData.base64EncodedString(),
            "providers": title.providerDataJSON.base64EncodedString(),
            "revision": title.metadataRevision,
            "refreshed": nullable(title.lastRefreshedAt?.timeIntervalSince1970),
            "score": nullable(title.score), "status": title.status.rawValue
        ]
        // All values above are JSON primitives; sorted keys make remaining ties stable.
        return (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])) ?? Data()
    }

    private static func identical(_ lhs: WatchEvent, _ rhs: WatchEvent) -> Bool {
        lhs.watchedAt == rhs.watchedAt && lhs.season == rhs.season
            && lhs.episode == rhs.episode && lhs.tmdbEpisodeId == rhs.tmdbEpisodeId
            && lhs.batchId == rhs.batchId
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
