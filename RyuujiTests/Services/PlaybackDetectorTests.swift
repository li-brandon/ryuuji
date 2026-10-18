import Foundation
import SwiftData
import Testing
@testable import Ryuuji

/// Detection never logs on its own; suggestions are logged or dismissed by the user (LIB-296).
struct PlaybackDetectorTests {
    let container: ModelContainer
    let context: ModelContext
    let watchLog: WatchLogService
    let detector: PlaybackDetector
    let episodes = Fixtures.season(1, count: 5)

    init() throws {
        container = try RyuujiStore.makeContainer(inMemory: true)
        context = ModelContext(container)
        watchLog = WatchLogService(context: context, today: { Fixtures.today })
        detector = PlaybackDetector(context: context, watchLog: watchLog, today: { Fixtures.today })
    }

    @discardableResult
    func addShow(_ name: String, status: ListStatus = .watching) -> Title {
        let title = Title(tmdbId: Int.random(in: 1...1_000_000), kind: .show, name: name, status: status)
        title.setSeasons(Fixtures.seasons(from: episodes))
        context.insert(title)
        try? context.save()
        return title
    }

    func eventCount() throws -> Int {
        try context.fetchCount(FetchDescriptor<WatchEvent>())
    }

    @Test func matchingTitleOffersSuggestionWithoutLogging() throws {
        let show = addShow("Frieren: Beyond Journey's End")
        detector.consider("Frieren: Beyond Journey's End - S01E03 - YouTube", from: "Safari")
        let suggestion = try #require(detector.suggestion)
        #expect(suggestion.key == TitleKey(show))
        #expect(suggestion.episode == episodes[2])
        #expect(suggestion.sourceName == "Safari")
        #expect(try eventCount() == 0)
    }

    @Test func logSuggestionLogsOnceAndClears() throws {
        let show = addShow("Frieren")
        detector.consider("Frieren S01E02", from: "VLC")
        detector.logSuggestion(undoManager: nil)
        #expect(detector.suggestion == nil)
        #expect(show.progress(today: Fixtures.today).isWatched(episodes[1]))
        #expect(try eventCount() == 1)

        // Same title again: already watched, nothing offered.
        detector.consider("Frieren S01E02", from: "VLC")
        #expect(detector.suggestion == nil)
    }

    @Test func dismissedSuggestionIsNotOfferedAgain() {
        addShow("Frieren")
        detector.consider("Frieren S01E02", from: "VLC")
        detector.dismissSuggestion()
        detector.consider("Frieren S01E02", from: "VLC")
        #expect(detector.suggestion == nil)

        detector.consider("Frieren S01E03", from: "VLC")
        #expect(detector.suggestion?.episode == episodes[2])
    }

    @Test(arguments: [ListStatus.completed, .dropped])
    func finishedOrDroppedShowsAreIgnored(status: ListStatus) {
        addShow("Frieren", status: status)
        detector.consider("Frieren S01E02", from: "VLC")
        #expect(detector.suggestion == nil)
    }

    @Test func unparseableTitleIsIgnored() {
        addShow("Frieren")
        detector.consider("Netflix", from: "Safari")
        #expect(detector.suggestion == nil)
    }

    @Test func detectionIsOffByDefault() {
        UserDefaults.standard.removeObject(forKey: PlaybackDetector.enabledKey)
        #expect(!PlaybackDetector.isEnabled)
    }

    @Test func sourcesMatchEntitlements() {
        #expect(Set(PlaybackSource.all.map(\.bundleId)).count == PlaybackSource.all.count)
        #expect(PlaybackSource.source(for: "com.apple.Safari")?.name == "Safari")
        #expect(PlaybackSource.source(for: "com.apple.finder") == nil)
    }
}
