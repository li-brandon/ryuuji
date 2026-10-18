import Foundation
import Testing
@testable import Ryuuji

/// Rewatch pass derivation (LIB-293).
struct RewatchProgressTests {
    let episodes = Fixtures.season(1, count: 3)

    func rewatch(_ counts: [Int], episodes: [EpisodeInfo]? = nil) -> RewatchProgress? {
        let episodes = episodes ?? self.episodes
        let events = zip(episodes, counts).flatMap { episode, count in
            Array(repeating: Fixtures.event(episode), count: count)
        }
        return Progress.compute(episodes: episodes, events: events, today: Fixtures.today).rewatch
    }

    @Test func nothingWatchedHasNoRewatch() {
        #expect(rewatch([0, 0, 0]) == nil)
    }

    @Test func freshlyFinishedShowStartsRewatchOne() throws {
        let pass = try #require(rewatch([1, 1, 1]))
        #expect(pass.number == 1)
        #expect(pass.next == episodes[0])
        #expect(pass.watchedCount == 0)
        #expect(pass.remaining == 3)
    }

    @Test func nextIsFirstEpisodeNotYetWatchedThisPass() throws {
        let pass = try #require(rewatch([2, 1, 1]))
        #expect(pass.number == 1)
        #expect(pass.next == episodes[1])
        #expect(pass.watchedCount == 1)
        #expect(pass.remaining == 2)
    }

    @Test func outOfOrderRewatchFillsGaps() throws {
        let pass = try #require(rewatch([1, 2, 1]))
        #expect(pass.next == episodes[0])
        #expect(pass.watchedCount == 1)
    }

    @Test func finishingAPassMovesToTheNextNumber() throws {
        let pass = try #require(rewatch([2, 2, 2]))
        #expect(pass.number == 2)
        #expect(pass.next == episodes[0])
        #expect(pass.watchedCount == 0)
    }

    @Test func extraWatchesDoNotCountTwice() throws {
        let pass = try #require(rewatch([4, 2, 2]))
        #expect(pass.number == 2)
        #expect(pass.next == episodes[1])
        #expect(pass.watchedCount == 1)
    }

    @Test func neverWatchedEpisodesAreNotInThePass() throws {
        let pass = try #require(rewatch([1, 1, 0]))
        #expect(pass.episodes == Array(episodes.prefix(2)))
        #expect(pass.number == 1)
    }

    @Test func specialsAndUnairedEpisodesAreIgnored() throws {
        let special = Fixtures.episode(0, 1)
        let unaired = Fixtures.episode(1, 4, airDate: Fixtures.future)
        let all = [special] + episodes + [unaired]
        let pass = try #require(rewatch([1, 2, 2, 2, 0], episodes: all))
        #expect(pass.number == 2)
        #expect(pass.episodes == episodes)
        #expect(pass.next == episodes[0])
    }

    @Test func perEpisodeRewatchCountsAreUnchanged() {
        let events = [episodes[0], episodes[0], episodes[0], episodes[1]].map { Fixtures.event($0) }
        let progress = Progress.compute(episodes: episodes, events: events, today: Fixtures.today)
        #expect(progress.rewatchCount(of: episodes[0]) == 2)
        #expect(progress.rewatchCount(of: episodes[1]) == 0)
        #expect(progress.remaining == 1)
    }
}
