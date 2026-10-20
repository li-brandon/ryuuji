import Foundation
import os

/// Build-time configuration read from the app's Info.plist.
nonisolated enum AppConfig {
    static let logger = Logger(subsystem: "moe.ryuuji.Ryuuji", category: "config")

    /// The TMDB API Read Access Token baked in by Config/Secrets.xcconfig, or nil. Only local
    /// builds have one; users of a release enter their own in Settings (`TMDBCredentials`).
    static var tmdbToken: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "TMDBToken") as? String else { return nil }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // An unset build setting leaves the literal "$(TMDB_TOKEN)" or an empty string.
        if token.isEmpty || token.hasPrefix("$(") { return nil }
        return token
    }

    static func logTokenSource(_ source: TMDBCredentials.Source) {
        logger.info("TMDB token source: \(String(describing: source), privacy: .public)")
    }
}
