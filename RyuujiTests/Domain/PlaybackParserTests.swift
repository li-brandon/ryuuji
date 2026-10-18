import Foundation
import Testing
@testable import Ryuuji

/// Tab title / file name parsing and library matching for playback detection (LIB-296).
struct PlaybackParserTests {
    // MARK: Parsing

    @Test(arguments: [
        ("Frieren - S01E05 - The Hero's Party", "Frieren", 1, 5),
        ("Severance S2E3 - Plex", "Severance", 2, 3),
        ("Breaking.Bad.S05E14.1080p.WEB.mkv", "Breaking Bad", 5, 14),
        ("The Office 3x12 | Jellyfin", "The Office", 3, 12),
        ("Frieren: Beyond Journey's End Season 1 Episode 5 - Phantoms of the Dead - Watch on Crunchyroll", "Frieren: Beyond Journey's End", 1, 5),
        ("(2) SPY x FAMILY Season 2 - Episode 3 - YouTube - Google Chrome", "SPY x FAMILY", 2, 3),
    ])
    func parsesSeasonAndEpisode(raw: String, name: String, season: Int, episode: Int) throws {
        let parsed = try #require(PlaybackTitleParser.parse(raw))
        #expect(parsed == ParsedPlayback(showName: name, season: season, episode: episode))
    }

    @Test(arguments: [
        ("Watch Frieren: Beyond Journey's End Episode 5 - Crunchyroll", "Frieren: Beyond Journey's End", 5),
        ("[SubsPlease] Sousou no Frieren - 05 (1080p) [A1B2C3D4].mkv", "Sousou no Frieren", 5),
        ("[Erai-raws] Dandadan - 12v2 [1080p].mkv", "Dandadan", 12),
        ("One Piece Ep. 1100 | HIDIVE", "One Piece", 1100),
    ])
    func parsesEpisodeOnly(raw: String, name: String, episode: Int) throws {
        let parsed = try #require(PlaybackTitleParser.parse(raw))
        #expect(parsed == ParsedPlayback(showName: name, season: nil, episode: episode))
    }

    @Test(arguments: ["Netflix", "Home - Crunchyroll", "Inbox (3) - Gmail", "", "S01E05"])
    func ignoresTitlesWithoutAnEpisode(raw: String) {
        #expect(PlaybackTitleParser.parse(raw) == nil)
    }

    // MARK: Matching

    let frierenKey = TitleKey(tmdbId: 209867, kind: .show)
    let spyKey = TitleKey(tmdbId: 120089, kind: .show)

    func candidate(_ key: TitleKey, names: [String], episodes: [EpisodeInfo], watched: [EpisodeInfo] = []) -> PlaybackCandidate {
        let progress = Progress.compute(episodes: episodes, events: watched.map { Fixtures.event($0) }, today: Fixtures.today)
        return PlaybackCandidate(key: key, names: names, progress: progress)
    }

    @Test func normalizationIgnoresCasePunctuationAndAccents() {
        #expect(PlaybackMatcher.normalize("Frieren: Beyond Journey’s End") == "frieren beyond journeys end")
        #expect(PlaybackMatcher.normalize("Pokémon") == "pokemon")
        #expect(PlaybackMatcher.normalize("SPY×FAMILY") == "spy family")
    }

    @Test func matchesExactNameAndEpisode() throws {
        let episodes = Fixtures.season(1, count: 10)
        let candidates = [
            candidate(frierenKey, names: ["Frieren: Beyond Journey's End", "葬送のフリーレン"], episodes: episodes),
            candidate(spyKey, names: ["SPY x FAMILY"], episodes: episodes),
        ]
        let parsed = ParsedPlayback(showName: "frieren beyond journey's end", season: 1, episode: 5)
        let match = try #require(PlaybackMatcher.match(parsed, in: candidates))
        #expect(match.key == frierenKey)
        #expect(match.episode == episodes[4])
    }

    @Test func matchesShortenedNameOnWordBoundary() throws {
        let episodes = Fixtures.season(1, count: 3)
        let candidates = [candidate(frierenKey, names: ["Frieren: Beyond Journey's End"], episodes: episodes)]
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "Frieren", season: 1, episode: 2), in: candidates)?.episode == episodes[1])
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "Frie", season: 1, episode: 2), in: candidates) == nil)
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "Frierenx", season: 1, episode: 2), in: candidates) == nil)
    }

    @Test func prefersExactMatchOverPrefix() throws {
        let episodes = Fixtures.season(1, count: 3)
        let attack = TitleKey(tmdbId: 1, kind: .show)
        let attackFinal = TitleKey(tmdbId: 2, kind: .show)
        let candidates = [
            candidate(attackFinal, names: ["Attack on Titan Final Season"], episodes: episodes),
            candidate(attack, names: ["Attack on Titan"], episodes: episodes),
        ]
        let match = PlaybackMatcher.match(ParsedPlayback(showName: "Attack on Titan", season: 1, episode: 1), in: candidates)
        #expect(match?.key == attack)
    }

    @Test func watchedEpisodesAreNotOffered() {
        let episodes = Fixtures.season(1, count: 3)
        let candidates = [candidate(frierenKey, names: ["Frieren"], episodes: episodes, watched: [episodes[0]])]
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "Frieren", season: 1, episode: 1), in: candidates) == nil)
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "Frieren", season: 1, episode: 9), in: candidates) == nil)
    }

    @Test func episodeOnlyPrefersUpNextThenAbsoluteNumbering() throws {
        let episodes = Fixtures.season(1, count: 12) + Fixtures.season(2, count: 12)
        let seasonOne = Array(episodes.prefix(12))

        // Season 1 done: "Episode 3" is S2E3 (up next is S2E1, so the earliest unwatched option).
        let midShow = [candidate(spyKey, names: ["SPY x FAMILY"], episodes: episodes, watched: seasonOne)]
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "SPY x FAMILY", season: nil, episode: 3), in: midShow)?.episode.code == "S2E3")

        // Up next wins: watched S1 and S2E1–2, "Episode 15" is absolute S2E3 = up next.
        let upNext = [candidate(spyKey, names: ["SPY x FAMILY"], episodes: episodes, watched: seasonOne + Array(episodes[12...13]))]
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "SPY x FAMILY", season: nil, episode: 15), in: upNext)?.episode.code == "S2E3")

        // Nothing watched: "Episode 3" is S1E3.
        let fresh = [candidate(spyKey, names: ["SPY x FAMILY"], episodes: episodes)]
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "SPY x FAMILY", season: nil, episode: 3), in: fresh)?.episode.code == "S1E3")
    }

    @Test func unknownShowDoesNotMatch() {
        let candidates = [candidate(frierenKey, names: ["Frieren"], episodes: Fixtures.season(1, count: 3))]
        #expect(PlaybackMatcher.match(ParsedPlayback(showName: "Dandadan", season: nil, episode: 1), in: candidates) == nil)
    }
}
