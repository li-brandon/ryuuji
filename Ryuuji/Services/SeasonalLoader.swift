import Foundation

/// Fetches a season's TV anime premieres from TMDB discover (LIB-294).
nonisolated enum SeasonalLoader {
    /// Pages fetched per season. TMDB pages hold 20 results, so this covers the 60 most
    /// popular premieres, which is more than a typical season's notable shows.
    static let maxPages = 3

    /// Shows first airing in `season`, most popular first. Results are re-checked with
    /// `AnimeClassifier` and the season bounds so the list matches the app's own anime rule.
    static func load(_ season: AnimeSeason, client: any TMDBClient, maxPages: Int = maxPages) async throws -> [SearchItem] {
        var items: [SearchItem] = []
        var seen: Set<Int> = []
        var page = 1
        var totalPages = 1
        repeat {
            let response = try await client.discoverAnimeTV(season: season, page: page)
            totalPages = response.totalPages
            for result in response.results where seen.insert(result.id).inserted {
                let item = SearchItem(result, kind: .show)
                if item.isAnime && season.contains(item.date) {
                    items.append(item)
                }
            }
            page += 1
        } while page <= min(totalPages, maxPages)
        return items
    }
}
