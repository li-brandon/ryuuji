import Foundation

/// How far back the Stats view looks.
nonisolated enum StatsRange: String, CaseIterable, Identifiable, Sendable {
    case fourWeeks
    case threeMonths
    case twelveMonths
    case allTime

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fourWeeks: "Last 4 Weeks"
        case .threeMonths: "Last 3 Months"
        case .twelveMonths: "Last 12 Months"
        case .allTime: "All Time"
        }
    }

    /// The earliest instant included, or nil for all time.
    func start(now: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        return switch self {
        case .fourWeeks: calendar.date(byAdding: .day, value: -27, to: today)
        case .threeMonths: calendar.date(byAdding: .month, value: -3, to: today)
        case .twelveMonths: calendar.date(byAdding: .month, value: -12, to: today)
        case .allTime: nil
        }
    }
}

/// Chart bucket width.
nonisolated enum StatsBucketSize: String, CaseIterable, Identifiable, Sendable {
    case week
    case month

    var id: String { rawValue }

    var label: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        }
    }

    var component: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        }
    }

    /// Start of the bucket containing `date`.
    func start(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: component, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}

/// What the aggregation needs from one title, free of SwiftData.
nonisolated struct StatsTitle: Sendable {
    var kind: Kind
    var isAnime: Bool
    var genres: [String]
    /// Movie runtime, or the show's typical episode runtime.
    var runtime: Int?
    var episodes: [EpisodeInfo]
    var events: [EventRef]
}

/// One watch event with everything the charts group by.
nonisolated struct StatsEvent: Hashable, Sendable {
    var watchedAt: Date
    var kind: Kind
    var isAnime: Bool
    var genres: [String]
    var minutes: Int
    /// True for any event that isn't the earliest for its episode (or movie).
    var isRewatch: Bool
}

/// Totals for one week or month.
nonisolated struct StatsBucket: Identifiable, Hashable, Sendable {
    var start: Date
    var firstWatches = 0
    var rewatches = 0
    var minutes = 0

    var id: Date { start }
    var watches: Int { firstWatches + rewatches }
    var hours: Double { Double(minutes) / 60 }
}

/// Totals for one slice of a breakdown (a kind, anime vs. other, or a genre).
nonisolated struct StatsSlice: Identifiable, Hashable, Sendable {
    var label: String
    var firstWatches = 0
    var rewatches = 0
    var minutes = 0

    var id: String { label }
    var watches: Int { firstWatches + rewatches }
    var hours: Double { Double(minutes) / 60 }
}

/// Number of titles with one score.
nonisolated struct ScoreBin: Identifiable, Hashable, Sendable {
    var score: Int
    var count: Int
    var id: Int { score }
}

/// Viewing statistics derived from watch events and title metadata (LIB-291).
nonisolated enum Stats {
    /// Runtime used when neither the episode nor the title has one.
    static func fallbackMinutes(kind: Kind, isAnime: Bool) -> Int {
        switch kind {
        case .movie: 100
        case .show: isAnime ? 24 : 45
        }
    }

    /// Flattens one title's events, flagging rewatches and estimating minutes.
    static func events(for title: StatsTitle) -> [StatsEvent] {
        let matcher = EpisodeMatcher(episodes: title.episodes)
        var seen: Set<String> = []
        return title.events
            .sorted { $0.watchedAt < $1.watchedAt }
            .map { ref in
                let episode = matcher.match(ref)
                let key = if let episode {
                    "id-\(episode.tmdbId)"
                } else if let id = ref.tmdbEpisodeId {
                    "id-\(id)"
                } else {
                    "\(ref.season ?? -1)x\(ref.episode ?? -1)"
                }
                let isRewatch = !seen.insert(key).inserted
                let minutes = episode?.runtime ?? title.runtime ?? fallbackMinutes(kind: title.kind, isAnime: title.isAnime)
                return StatsEvent(
                    watchedAt: ref.watchedAt,
                    kind: title.kind,
                    isAnime: title.isAnime,
                    genres: title.genres,
                    minutes: minutes,
                    isRewatch: isRewatch
                )
            }
    }

    static func events(for titles: [StatsTitle]) -> [StatsEvent] {
        titles.flatMap(events(for:))
    }

    /// Events on or after `start` and no later than `now`.
    static func filter(_ events: [StatsEvent], from start: Date?, to now: Date) -> [StatsEvent] {
        events.filter { event in
            event.watchedAt <= now && (start.map { event.watchedAt >= $0 } ?? true)
        }
    }

    /// One bucket per week or month from the range start (or the earliest event) through
    /// `now`, including empty ones so the chart's time axis has no gaps.
    static func buckets(
        _ events: [StatsEvent],
        size: StatsBucketSize,
        from start: Date?,
        to now: Date,
        calendar: Calendar = .current
    ) -> [StatsBucket] {
        guard let first = start ?? events.map(\.watchedAt).min() else { return [] }

        var byStart: [Date: StatsBucket] = [:]
        var cursor = size.start(of: first, calendar: calendar)
        let last = size.start(of: now, calendar: calendar)
        while cursor <= last {
            byStart[cursor] = StatsBucket(start: cursor)
            guard let next = calendar.date(byAdding: size.component, value: 1, to: cursor) else { break }
            cursor = next
        }

        for event in events {
            let key = size.start(of: event.watchedAt, calendar: calendar)
            var bucket = byStart[key] ?? StatsBucket(start: key)
            if event.isRewatch { bucket.rewatches += 1 } else { bucket.firstWatches += 1 }
            bucket.minutes += event.minutes
            byStart[key] = bucket
        }
        return byStart.values.sorted { $0.start < $1.start }
    }

    /// Totals per kind, in `Kind.allCases` order, omitting kinds with no events.
    static func byKind(_ events: [StatsEvent]) -> [StatsSlice] {
        let slices = slices(events) { [$0.kind == .show ? "Shows" : "Movies"] }
        return ["Shows", "Movies"].compactMap { label in slices.first { $0.label == label } }
    }

    /// Anime vs. everything else, omitting an empty side.
    static func byOrigin(_ events: [StatsEvent]) -> [StatsSlice] {
        let slices = slices(events) { [$0.isAnime ? "Anime" : "Other"] }
        return ["Anime", "Other"].compactMap { label in slices.first { $0.label == label } }
    }

    /// Totals per genre, most watched first. An event counts once for each of its title's
    /// genres; titles without genres are grouped under "Unknown".
    static func byGenre(_ events: [StatsEvent]) -> [StatsSlice] {
        slices(events) { $0.genres.isEmpty ? ["Unknown"] : $0.genres }
            .sorted { ($1.watches, $0.label) < ($0.watches, $1.label) }
    }

    /// Titles per score 1–10, with empty scores included. Unscored titles are ignored.
    static func scoreHistogram(_ scores: [Int?]) -> [ScoreBin] {
        var counts: [Int: Int] = [:]
        for case let score? in scores where (1...10).contains(score) {
            counts[score, default: 0] += 1
        }
        return (1...10).map { ScoreBin(score: $0, count: counts[$0] ?? 0) }
    }

    private static func slices(_ events: [StatsEvent], labels: (StatsEvent) -> [String]) -> [StatsSlice] {
        var byLabel: [String: StatsSlice] = [:]
        for event in events {
            for label in Set(labels(event)) {
                var slice = byLabel[label] ?? StatsSlice(label: label)
                if event.isRewatch { slice.rewatches += 1 } else { slice.firstWatches += 1 }
                slice.minutes += event.minutes
                byLabel[label] = slice
            }
        }
        return Array(byLabel.values)
    }
}
