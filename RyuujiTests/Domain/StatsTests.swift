import Foundation
import Testing
@testable import Ryuuji

struct StatsTests {
    /// Gregorian, Monday-first, UTC, so bucket boundaries don't depend on the test machine.
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func show(
        episodes: [EpisodeInfo],
        events: [EventRef],
        isAnime: Bool = true,
        genres: [String] = ["Animation"],
        runtime: Int? = nil
    ) -> StatsTitle {
        StatsTitle(kind: .show, isAnime: isAnime, genres: genres, runtime: runtime, episodes: episodes, events: events)
    }

    func event(watchedAt: Date, kind: Kind = .show, isAnime: Bool = false, genres: [String] = [], minutes: Int = 30, isRewatch: Bool = false) -> StatsEvent {
        StatsEvent(watchedAt: watchedAt, kind: kind, isAnime: isAnime, genres: genres, minutes: minutes, isRewatch: isRewatch)
    }

    // MARK: Event flattening

    @Test func laterEventsForSameEpisodeAreRewatches() {
        let episodes = Fixtures.season(1, count: 2)
        let title = show(episodes: episodes, events: [
            Fixtures.event(episodes[0], at: date(2026, 3, 3)),
            Fixtures.event(episodes[1], at: date(2026, 3, 2)),
            Fixtures.event(episodes[0], at: date(2026, 3, 1)),
        ])
        let events = Stats.events(for: title).sorted { $0.watchedAt < $1.watchedAt }
        #expect(events.map(\.isRewatch) == [false, false, true])
    }

    @Test func eventsWithoutIdMatchTheSameEpisodeAsIdEvents() {
        let episode = Fixtures.episode(1, 1)
        let title = show(episodes: [episode], events: [
            Fixtures.event(episode, at: date(2026, 3, 1)),
            EventRef(season: 1, episode: 1, tmdbEpisodeId: nil, watchedAt: date(2026, 3, 2)),
        ])
        #expect(Stats.events(for: title).filter(\.isRewatch).count == 1)
    }

    @Test func movieRewatchesAreFlagged() {
        let movie = StatsTitle(kind: .movie, isAnime: false, genres: ["Drama"], runtime: 120, episodes: [], events: [
            Fixtures.movieEvent(at: date(2026, 1, 1)),
            Fixtures.movieEvent(at: date(2026, 2, 1)),
        ])
        let events = Stats.events(for: movie)
        #expect(events.map(\.isRewatch) == [false, true])
        #expect(events.allSatisfy { $0.minutes == 120 })
    }

    @Test func minutesPreferEpisodeThenTitleThenFallback() {
        var withRuntime = Fixtures.episode(1, 1)
        withRuntime.runtime = 50
        var noRuntime = Fixtures.episode(1, 2)
        noRuntime.runtime = nil

        let titled = show(episodes: [withRuntime, noRuntime], events: [
            Fixtures.event(withRuntime), Fixtures.event(noRuntime),
        ], runtime: 40)
        #expect(Stats.events(for: titled).map(\.minutes).sorted() == [40, 50])

        let anime = show(episodes: [noRuntime], events: [Fixtures.event(noRuntime)], isAnime: true)
        #expect(Stats.events(for: anime).map(\.minutes) == [24])

        let drama = show(episodes: [noRuntime], events: [Fixtures.event(noRuntime)], isAnime: false)
        #expect(Stats.events(for: drama).map(\.minutes) == [45])

        let movie = StatsTitle(kind: .movie, isAnime: false, genres: [], runtime: nil, episodes: [], events: [Fixtures.movieEvent()])
        #expect(Stats.events(for: movie).map(\.minutes) == [100])
    }

    @Test func orphanEventsUseTitleRuntime() {
        let orphan = EventRef(season: 9, episode: 9, tmdbEpisodeId: 99_999, watchedAt: date(2026, 1, 1))
        let title = show(episodes: [], events: [orphan], runtime: 30)
        let events = Stats.events(for: title)
        #expect(events.count == 1)
        #expect(events[0].minutes == 30)
        #expect(!events[0].isRewatch)
    }

    // MARK: Range

    @Test func rangeStarts() {
        let now = date(2026, 6, 15, hour: 18)
        #expect(StatsRange.fourWeeks.start(now: now, calendar: calendar) == date(2026, 5, 19, hour: 0))
        #expect(StatsRange.threeMonths.start(now: now, calendar: calendar) == date(2026, 3, 15, hour: 0))
        #expect(StatsRange.twelveMonths.start(now: now, calendar: calendar) == date(2025, 6, 15, hour: 0))
        #expect(StatsRange.allTime.start(now: now, calendar: calendar) == nil)
    }

    @Test func filterKeepsEventsInsideRange() {
        let events = [
            event(watchedAt: date(2026, 1, 1)),
            event(watchedAt: date(2026, 3, 1)),
            event(watchedAt: date(2026, 9, 1)),
        ]
        let kept = Stats.filter(events, from: date(2026, 2, 1), to: date(2026, 6, 1))
        #expect(kept.map(\.watchedAt) == [date(2026, 3, 1)])
        #expect(Stats.filter(events, from: nil, to: date(2026, 6, 1)).count == 2)
    }

    @Test func rewatchStatusIsDecidedBeforeFiltering() {
        let episode = Fixtures.episode(1, 1)
        let title = show(episodes: [episode], events: [
            Fixtures.event(episode, at: date(2025, 1, 1)),
            Fixtures.event(episode, at: date(2026, 5, 1)),
        ])
        let recent = Stats.filter(Stats.events(for: title), from: date(2026, 1, 1), to: date(2026, 6, 1))
        #expect(recent.map(\.isRewatch) == [true])
    }

    // MARK: Buckets

    @Test func weeklyBucketsSplitOnMonday() {
        // 2026-06-07 is a Sunday; 2026-06-08 a Monday.
        let events = [
            event(watchedAt: date(2026, 6, 7), minutes: 24),
            event(watchedAt: date(2026, 6, 8), minutes: 24, isRewatch: true),
            event(watchedAt: date(2026, 6, 9), minutes: 30),
        ]
        let buckets = Stats.buckets(events, size: .week, from: date(2026, 6, 1), to: date(2026, 6, 10), calendar: calendar)
        #expect(buckets.map(\.start) == [date(2026, 6, 1, hour: 0), date(2026, 6, 8, hour: 0)])
        #expect(buckets[0].firstWatches == 1)
        #expect(buckets[1].firstWatches == 1)
        #expect(buckets[1].rewatches == 1)
        #expect(buckets[1].minutes == 54)
        #expect(buckets[1].hours == 0.9)
    }

    @Test func monthlyBucketsIncludeEmptyMonths() {
        let events = [event(watchedAt: date(2026, 1, 31)), event(watchedAt: date(2026, 4, 1))]
        let buckets = Stats.buckets(events, size: .month, from: nil, to: date(2026, 4, 20), calendar: calendar)
        #expect(buckets.map(\.watches) == [1, 0, 0, 1])
        #expect(buckets.first?.start == date(2026, 1, 1, hour: 0))
    }

    @Test func noEventsAndNoStartMeansNoBuckets() {
        #expect(Stats.buckets([], size: .week, from: nil, to: date(2026, 1, 1), calendar: calendar).isEmpty)
    }

    // MARK: Breakdowns

    @Test func kindAndOriginPartitionEvents() {
        let events = [
            event(watchedAt: date(2026, 1, 1), kind: .show, isAnime: true, minutes: 24),
            event(watchedAt: date(2026, 1, 1), kind: .show, isAnime: false, minutes: 60, isRewatch: true),
            event(watchedAt: date(2026, 1, 1), kind: .movie, isAnime: true, minutes: 120),
        ]
        let kinds = Stats.byKind(events)
        #expect(kinds.map(\.label) == ["Shows", "Movies"])
        #expect(kinds[0].firstWatches == 1 && kinds[0].rewatches == 1 && kinds[0].minutes == 84)
        #expect(kinds[1].watches == 1)

        let origin = Stats.byOrigin(events)
        #expect(origin.map(\.label) == ["Anime", "Other"])
        #expect(origin[0].watches == 2 && origin[0].minutes == 144)
        #expect(origin[1].rewatches == 1)
    }

    @Test func emptySlicesAreOmitted() {
        let events = [event(watchedAt: date(2026, 1, 1), kind: .movie, isAnime: true)]
        #expect(Stats.byKind(events).map(\.label) == ["Movies"])
        #expect(Stats.byOrigin(events).map(\.label) == ["Anime"])
    }

    @Test func genresCountOncePerGenreAndSortByWatches() {
        let events = [
            event(watchedAt: date(2026, 1, 1), genres: ["Animation", "Comedy"]),
            event(watchedAt: date(2026, 1, 1), genres: ["Animation", "Drama"]),
            event(watchedAt: date(2026, 1, 1), genres: ["Animation", "Animation"]),
            event(watchedAt: date(2026, 1, 1), genres: []),
        ]
        let genres = Stats.byGenre(events)
        #expect(genres.map(\.label) == ["Animation", "Comedy", "Drama", "Unknown"])
        #expect(genres.map(\.watches) == [3, 1, 1, 1])
    }

    // MARK: Scores

    @Test func scoreHistogramCoversOneToTen() {
        let bins = Stats.scoreHistogram([8, 8, 10, nil, 3, 0, 11])
        #expect(bins.map(\.score) == Array(1...10))
        #expect(bins.first { $0.score == 8 }?.count == 2)
        #expect(bins.first { $0.score == 10 }?.count == 1)
        #expect(bins.first { $0.score == 3 }?.count == 1)
        #expect(bins.reduce(0) { $0 + $1.count } == 4)
    }
}
