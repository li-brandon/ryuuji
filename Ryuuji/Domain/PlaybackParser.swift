import Foundation

/// What a browser tab title or media file name says is playing.
nonisolated struct ParsedPlayback: Hashable, Sendable {
    var showName: String
    /// Nil when the source only gives an episode number (absolute or within an unknown season).
    var season: Int?
    var episode: Int
}

/// Extracts show name, season and episode from tab titles and file names (LIB-296), e.g.
/// "Frieren - S01E05 - Episode Title", "Watch Frieren Episode 5 - Crunchyroll",
/// "[SubsPlease] Sousou no Frieren - 05 (1080p) [ABCD1234].mkv".
nonisolated enum PlaybackTitleParser {
    /// Trailing site and browser names, matched case-insensitively after a separator.
    private static let siteSuffixes = [
        "crunchyroll", "watch on crunchyroll", "hidive", "youtube", "plex", "jellyfin", "emby",
        "google chrome", "safari", "arc", "brave", "microsoft edge", "mozilla firefox", "vlc media player",
        "quicktime player", "netflix", "prime video", "hulu",
    ]
    private static let mediaExtensions = ["mkv", "mp4", "m4v", "avi", "webm", "mov", "ts"]

    static func parse(_ raw: String) -> ParsedPlayback? {
        var text = clean(raw)
        guard !text.isEmpty else { return nil }

        // Most specific patterns first.
        let patterns: [(String, (NSTextCheckingResult, String) -> (season: Int?, episode: Int)?)] = [
            (#"(?i)\bS(\d{1,2})\s*[ ._-]?\s*E(\d{1,4})\b"#, { m, s in (int(m, 1, s), int(m, 2, s)!) }),
            (#"(?i)\b(\d{1,2})x(\d{1,3})\b"#, { m, s in (int(m, 1, s), int(m, 2, s)!) }),
            (#"(?i)\bSeason\s+(\d{1,2})\W{0,3}\s*(?:Episode|Ep\.?)\s*(\d{1,4})\b"#, { m, s in (int(m, 1, s), int(m, 2, s)!) }),
            (#"(?i)\b(?:Episode|Ep\.?)\s*(\d{1,4})\b"#, { m, s in (nil, int(m, 1, s)!) }),
            (#"\s[-–—]\s+(\d{1,4})(?:v\d)?(?=\s|$)"#, { m, s in (nil, int(m, 1, s)!) }),
        ]

        // Crunchyroll prefixes titles with "Watch ".
        if text.lowercased().hasPrefix("watch ") {
            text = String(text.dropFirst(6))
        }

        for (pattern, extract) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range, in: text),
                  let numbers = extract(match, text)
            else { continue }
            let name = trimSeparators(String(text[..<range.lowerBound]))
                .replacingOccurrences(of: #"(?i)\s+Season\s+\d{1,2}$"#, with: "", options: .regularExpression)
            guard !name.isEmpty, numbers.episode > 0 else { continue }
            return ParsedPlayback(showName: name, season: numbers.season, episode: numbers.episode)
        }
        return nil
    }

    /// Strips notification counts, file extensions, release-group tags, site suffixes and
    /// dot/underscore word separators.
    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // "(3) Video - YouTube"
        text = text.replacingOccurrences(of: #"^\(\d+\)\s*"#, with: "", options: .regularExpression)

        if let dot = text.lastIndex(of: "."), mediaExtensions.contains(text[text.index(after: dot)...].lowercased()) {
            text = String(text[..<dot])
        }

        // Release-group and quality tags: "[SubsPlease]", "(1080p)", "[ABCD1234]".
        text = text.replacingOccurrences(of: #"\[[^\]]*\]|\((?:\d{3,4}p|[^)]*(?:HEVC|x26[45]|WEB|BD)[^)]*)\)"#, with: " ", options: [.regularExpression, .caseInsensitive])

        // File names often use dots or underscores for spaces.
        if !text.contains(" ") {
            text = text.replacingOccurrences(of: #"[._]"#, with: " ", options: .regularExpression)
        } else {
            text = text.replacingOccurrences(of: "_", with: " ")
        }

        // Peel trailing "- Site" / "| Site" segments, repeatedly ("… - YouTube - Google Chrome").
        var changed = true
        while changed {
            changed = false
            for separator in [" - ", " | ", " – ", " — "] {
                guard let range = text.range(of: separator, options: .backwards) else { continue }
                let tail = text[range.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
                if siteSuffixes.contains(tail) {
                    text = String(text[..<range.lowerBound])
                    changed = true
                }
            }
        }

        return text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func trimSeparators(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:|·,").union(.whitespaces))
    }

    private static func int(_ match: NSTextCheckingResult, _ group: Int, _ text: String) -> Int? {
        guard let range = Range(match.range(at: group), in: text) else { return nil }
        return Int(text[range])
    }
}

/// A library show detection can match against.
nonisolated struct PlaybackCandidate: Sendable {
    var key: TitleKey
    var names: [String]
    var progress: Progress
}

/// A detected episode, ready to offer as "Log SxEy?".
nonisolated struct PlaybackMatch: Hashable, Sendable {
    var key: TitleKey
    var episode: EpisodeInfo
}

/// Matches parsed playback to a library show and episode (LIB-296).
nonisolated enum PlaybackMatcher {
    /// The best match, or nil when no show matches or the episode is already watched.
    static func match(_ parsed: ParsedPlayback, in candidates: [PlaybackCandidate]) -> PlaybackMatch? {
        let wanted = normalize(parsed.showName)
        guard !wanted.isEmpty else { return nil }

        // Prefer exact name matches, then the longest prefix match on whole words.
        var best: (candidate: PlaybackCandidate, score: Int)?
        for candidate in candidates {
            for name in candidate.names.map(normalize) where !name.isEmpty {
                let score: Int
                if name == wanted {
                    score = 10_000 + name.count
                } else if isWordPrefix(wanted, of: name) || isWordPrefix(name, of: wanted) {
                    score = min(name.count, wanted.count)
                } else {
                    continue
                }
                if score >= 4, score > (best?.score ?? 0) {
                    best = (candidate, score)
                }
            }
        }
        guard let candidate = best?.candidate,
              let episode = episode(parsed, in: candidate)
        else { return nil }
        return PlaybackMatch(key: candidate.key, episode: episode)
    }

    static func episode(_ parsed: ParsedPlayback, in candidate: PlaybackCandidate) -> EpisodeInfo? {
        let progress = candidate.progress
        let regular = progress.airedRegular
        let offerable: (EpisodeInfo) -> Bool = { !progress.isWatched($0) }

        if let season = parsed.season {
            return regular.first { $0.season == season && $0.number == parsed.episode }.flatMap { offerable($0) ? $0 : nil }
        }

        // Episode number only: within-season numbering or absolute numbering. Prefer what's up
        // next, then the earliest unwatched option.
        var options = regular.filter { $0.number == parsed.episode }
        if parsed.episode <= regular.count {
            let absolute = regular[parsed.episode - 1]
            if !options.contains(absolute) { options.append(absolute) }
        }
        if let upNext = progress.next, options.contains(upNext) { return upNext }
        return options.first(where: offerable)
    }

    /// Lowercased, diacritics folded, punctuation dropped, whitespace collapsed.
    static func normalize(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func isWordPrefix(_ prefix: String, of text: String) -> Bool {
        text.hasPrefix(prefix + " ")
    }
}
