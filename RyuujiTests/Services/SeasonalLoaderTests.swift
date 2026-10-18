import Foundation
import Testing
@testable import Ryuuji

/// Seasonal chart loading against the recorded Fall 2025 discover page (LIB-294).
struct SeasonalLoaderTests {
    let fall2025 = AnimeSeason(year: 2025, quarter: .fall)

    func page(_ number: Int, of total: Int, results: [[String: Any]]) throws -> TMDBDiscoverResponse {
        let json: [String: Any] = ["page": number, "total_pages": total, "results": results]
        return try TMDBJSON.decoder.decode(TMDBDiscoverResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func result(id: Int, date: String, genres: [Int] = [16], countries: [String] = ["JP"]) -> [String: Any] {
        ["id": id, "name": "Show \(id)", "first_air_date": date, "genre_ids": genres, "origin_country": countries, "original_language": "ja"]
    }

    @Test func discoverFixtureDecodes() throws {
        let response = try FixtureFile.decode(TMDBDiscoverResponse.self, "discover-tv-anime-2025-fall")
        #expect(response.page == 1)
        #expect(response.totalPages >= 1)
        #expect(response.results.count == 20)

        let items = response.results.map { SearchItem($0, kind: .show) }
        #expect(items.allSatisfy { $0.kind == .show && $0.isAnime })
        #expect(items.allSatisfy { fall2025.contains($0.date) })
        #expect(items.allSatisfy { $0.year == "2025" })
        #expect(items.contains { $0.posterPath != nil })
        #expect(items.allSatisfy { !$0.name.isEmpty && $0.name != "Untitled" })
    }

    @Test func discoverQueryTargetsSeason() {
        let query = LiveTMDBClient.discoverQuery(season: fall2025, page: 2)
        #expect(query["first_air_date.gte"] == "2025-10-01")
        #expect(query["first_air_date.lte"] == "2025-12-31")
        #expect(query["with_genres"] == "16")
        #expect(query["with_origin_country"] == "JP")
        #expect(query["sort_by"] == "popularity.desc")
        #expect(query["page"] == "2")
    }

    @Test func loaderUsesFixturePage() async throws {
        let client = FakeTMDBClient()
        let fixture = try FixtureFile.decode(TMDBDiscoverResponse.self, "discover-tv-anime-2025-fall")
        let single = try page(1, of: 1, results: [])
        client.update { $0.discoverPages[1] = TMDBDiscoverResponse(page: 1, results: fixture.results, totalPages: single.totalPages) }

        let items = try await SeasonalLoader.load(fall2025, client: client)
        #expect(items.map(\.tmdbId) == fixture.results.map(\.id))
    }

    @Test func loaderFetchesUpToMaxPagesAndDedupes() async throws {
        let client = FakeTMDBClient()
        try client.update {
            $0.discoverPages[1] = try page(1, of: 5, results: [result(id: 1, date: "2025-10-01"), result(id: 2, date: "2025-10-02")])
            $0.discoverPages[2] = try page(2, of: 5, results: [result(id: 2, date: "2025-10-02"), result(id: 3, date: "2025-11-01")])
            $0.discoverPages[3] = try page(3, of: 5, results: [result(id: 4, date: "2025-12-31")])
        }

        let items = try await SeasonalLoader.load(fall2025, client: client)
        #expect(items.map(\.tmdbId) == [1, 2, 3, 4])
        #expect(client.requestCount == 3)
    }

    @Test func loaderStopsAtLastPage() async throws {
        let client = FakeTMDBClient()
        try client.update { $0.discoverPages[1] = try page(1, of: 1, results: [result(id: 1, date: "2025-10-05")]) }
        _ = try await SeasonalLoader.load(fall2025, client: client)
        #expect(client.requestCount == 1)
    }

    @Test func loaderDropsNonAnimeAndOutOfSeasonResults() async throws {
        let client = FakeTMDBClient()
        try client.update {
            $0.discoverPages[1] = try page(1, of: 1, results: [
                result(id: 1, date: "2025-10-05"),
                result(id: 2, date: "2025-10-05", genres: [18]),
                result(id: 3, date: "2025-09-30"),
                result(id: 4, date: ""),
            ])
        }
        let items = try await SeasonalLoader.load(fall2025, client: client)
        #expect(items.map(\.tmdbId) == [1])
    }

    @Test func loaderPropagatesFailures() async {
        let client = FakeTMDBClient()
        client.update { $0.failing = true }
        await #expect(throws: TMDBError.httpStatus(503)) {
            try await SeasonalLoader.load(fall2025, client: client)
        }
    }
}
