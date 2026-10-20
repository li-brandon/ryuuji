import Charts
import SwiftData
import SwiftUI

/// Viewing statistics computed from the watch log and title metadata (LIB-291).
struct StatsView: View {
    @Query private var titles: [Title]

    @SceneStorage("stats.range") private var range: StatsRange = .threeMonths
    @SceneStorage("stats.bucket") private var bucketSize: StatsBucketSize = .week

    var body: some View {
        let now = Date.now
        let start = range.start(now: now)
        let events = Stats.filter(Stats.events(for: titles.map(\.statsInput)), from: start, to: now)
        let buckets = Stats.buckets(events, size: bucketSize, from: start, to: now)
        let scores = Stats.scoreHistogram(titles.map(\.score))

        Group {
            if titles.isEmpty {
                ContentUnavailableView {
                    Label("No Stats Yet", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("Log episodes and movies to see your viewing statistics.")
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        SummaryTiles(events: events)
                        if events.isEmpty {
                            Text("Nothing watched in this range.")
                                .foregroundStyle(.secondary)
                        } else {
                            WatchesChart(buckets: buckets, bucketSize: bucketSize)
                            HoursChart(buckets: buckets, bucketSize: bucketSize)
                            HStack(alignment: .top, spacing: 24) {
                                BreakdownChart(title: "By Kind", slices: Stats.byKind(events))
                                BreakdownChart(title: "Anime vs. Other", slices: Stats.byOrigin(events))
                            }
                            BreakdownChart(title: "By Genre", slices: Array(Stats.byGenre(events).prefix(12)))
                        }
                        ScoreChart(bins: scores)
                    }
                    .padding(24)
                    .frame(maxWidth: 900, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Stats")
        .toolbar {
            ToolbarItem {
                Picker("Group By", selection: $bucketSize) {
                    ForEach(StatsBucketSize.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Group charts by week or month")
            }
            ToolbarItem {
                Picker("Range", selection: $range) {
                    ForEach(StatsRange.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                .help("Date range")
            }
        }
    }
}

/// Series colors shared by every chart: first watches vs. rewatches.
private enum WatchSeries {
    static let first = "First Watch"
    static let rewatch = "Rewatch"
    static let scale: KeyValuePairs<String, Color> = [first: .accentColor, rewatch: .purple]
}

private struct SummaryTiles: View {
    let events: [StatsEvent]

    var body: some View {
        let episodes = events.filter { $0.kind == .show }.count
        let movies = events.filter { $0.kind == .movie }.count
        let rewatches = events.filter(\.isRewatch).count
        let hours = Double(events.reduce(0) { $0 + $1.minutes }) / 60

        HStack(spacing: 12) {
            Tile(value: episodes.formatted(), label: episodes == 1 ? "Episode" : "Episodes")
            Tile(value: movies.formatted(), label: movies == 1 ? "Movie" : "Movies")
            Tile(value: hours.formatted(.number.precision(.fractionLength(0...1))), label: "Hours")
            Tile(value: rewatches.formatted(), label: rewatches == 1 ? "Rewatch" : "Rewatches")
        }
    }

    private struct Tile: View {
        let value: String
        let label: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title.bold().monospacedDigit())
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
        }
    }
}

private struct ChartSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
    }
}

private struct WatchesChart: View {
    let buckets: [StatsBucket]
    let bucketSize: StatsBucketSize

    var body: some View {
        ChartSection(title: "Episodes & Movies Watched") {
            Chart {
                ForEach(buckets) { bucket in
                    BarMark(
                        x: .value(bucketSize.label, bucket.start, unit: bucketSize.component),
                        y: .value("Watches", bucket.firstWatches)
                    )
                    .foregroundStyle(by: .value("Series", WatchSeries.first))
                    BarMark(
                        x: .value(bucketSize.label, bucket.start, unit: bucketSize.component),
                        y: .value("Watches", bucket.rewatches)
                    )
                    .foregroundStyle(by: .value("Series", WatchSeries.rewatch))
                }
            }
            .chartForegroundStyleScale(WatchSeries.scale)
            .chartLegend(position: .top, alignment: .leading)
            .frame(height: 220)
        }
    }
}

private struct HoursChart: View {
    let buckets: [StatsBucket]
    let bucketSize: StatsBucketSize

    var body: some View {
        ChartSection(title: "Hours Watched") {
            Chart(buckets) { bucket in
                BarMark(
                    x: .value(bucketSize.label, bucket.start, unit: bucketSize.component),
                    y: .value("Hours", bucket.hours)
                )
                .foregroundStyle(.teal)
            }
            .frame(height: 180)
        }
    }
}

private struct BreakdownChart: View {
    let title: String
    let slices: [StatsSlice]

    var body: some View {
        ChartSection(title: title) {
            Chart {
                ForEach(slices) { slice in
                    BarMark(x: .value("Watches", slice.firstWatches), y: .value("Group", slice.label))
                        .foregroundStyle(by: .value("Series", WatchSeries.first))
                    BarMark(x: .value("Watches", slice.rewatches), y: .value("Group", slice.label))
                        .foregroundStyle(by: .value("Series", WatchSeries.rewatch))
                        .annotation(position: .trailing) {
                            Text("\(slice.watches) · \(slice.hours.formatted(.number.precision(.fractionLength(0...1)))) h")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .chartForegroundStyleScale(WatchSeries.scale)
            .chartLegend(.hidden)
            .frame(height: CGFloat(max(slices.count, 1)) * 30 + 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScoreChart: View {
    let bins: [ScoreBin]

    var body: some View {
        ChartSection(title: "Score Distribution") {
            if bins.allSatisfy({ $0.count == 0 }) {
                Text("Score titles in their detail view to see the distribution.")
                    .foregroundStyle(.secondary)
            } else {
                Chart(bins) { bin in
                    BarMark(x: .value("Score", "\(bin.score)"), y: .value("Titles", bin.count))
                        .foregroundStyle(.yellow.gradient)
                }
                .frame(height: 180)
                Text("All scored titles, regardless of date range.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
