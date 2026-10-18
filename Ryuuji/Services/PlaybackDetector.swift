import AppKit
import Foundation
import Observation
import SwiftData
import os

/// An app whose front tab or playing item Ryuuji can read with Apple Events.
nonisolated struct PlaybackSource: Hashable, Sendable {
    var bundleId: String
    var name: String
    /// AppleScript returning the front tab's title or the playing item's name, or "".
    var script: String

    private static func chromium(_ bundleId: String, _ name: String) -> PlaybackSource {
        PlaybackSource(bundleId: bundleId, name: name, script: """
            tell application id "\(bundleId)"
                if (count of windows) is 0 then return ""
                return title of active tab of front window
            end tell
            """)
    }

    /// Must match `com.apple.security.temporary-exception.apple-events` in Ryuuji.entitlements.
    static let all: [PlaybackSource] = [
        PlaybackSource(bundleId: "com.apple.Safari", name: "Safari", script: """
            tell application id "com.apple.Safari"
                if (count of windows) is 0 then return ""
                return name of current tab of front window
            end tell
            """),
        chromium("com.google.Chrome", "Google Chrome"),
        chromium("company.thebrowser.Browser", "Arc"),
        chromium("com.brave.Browser", "Brave"),
        chromium("com.microsoft.edgemac", "Microsoft Edge"),
        PlaybackSource(bundleId: "org.videolan.vlc", name: "VLC", script: """
            tell application id "org.videolan.vlc"
                if not playing then return ""
                return name of current item
            end tell
            """),
        PlaybackSource(bundleId: "com.apple.QuickTimePlayerX", name: "QuickTime Player", script: """
            tell application id "com.apple.QuickTimePlayerX"
                if (count of documents) is 0 then return ""
                return name of front document
            end tell
            """),
    ]

    static func source(for bundleId: String?) -> PlaybackSource? {
        all.first { $0.bundleId == bundleId }
    }
}

/// A detected episode offered to the user as a one-click log.
struct PlaybackSuggestion: Equatable, Identifiable {
    var key: TitleKey
    var titleName: String
    var episode: EpisodeInfo
    var sourceName: String

    var id: String { "\(key.kind.rawValue)-\(key.tmdbId)-\(episode.tmdbId)" }
}

/// Runs AppleScript on one serial queue, so `NSAppleScript` is never used concurrently.
nonisolated final class AppleScriptRunner: Sendable {
    enum Outcome: Sendable {
        case title(String)
        /// The user declined (or hasn't granted) Automation access to the app.
        case notPermitted
        case failed
    }

    private let queue = DispatchQueue(label: "moe.ryuuji.Ryuuji.applescript")

    func run(_ source: PlaybackSource) async -> Outcome {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: Self.runSync(source))
            }
        }
    }

    private static func runSync(_ source: PlaybackSource) -> Outcome {
        // Asks for Automation access the first time; blocks this queue, not the UI.
        let target = NSAppleEventDescriptor(bundleIdentifier: source.bundleId)
        let permission = AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), true)
        guard permission == noErr else {
            return permission == OSStatus(errAEEventNotPermitted) ? .notPermitted : .failed
        }
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source.script)?.executeAndReturnError(&error), error == nil else {
            return .failed
        }
        return .title(result.stringValue ?? "")
    }
}

/// Opt-in playback detection (LIB-296): polls the frontmost supported browser or player,
/// parses its title, and offers a matching library episode as a "Log SxEy?" suggestion.
/// It never logs on its own.
@Observable
final class PlaybackDetector {
    static let enabledKey = "playbackDetectionEnabled"
    static let pollInterval: Duration = .seconds(15)

    /// The current offer, shown in the main window and the menu bar extra.
    private(set) var suggestion: PlaybackSuggestion?
    /// Apps the user declined Automation access for, shown in Settings.
    private(set) var deniedSources: Set<String> = []

    private let context: ModelContext
    private let watchLog: WatchLogService
    private let runner = AppleScriptRunner()
    private let today: () -> String
    private let logger = Logger(subsystem: "moe.ryuuji.Ryuuji", category: "playback")
    /// Suggestion ids the user dismissed or logged; never offered again this session.
    private var handled: Set<String> = []

    init(context: ModelContext, watchLog: WatchLogService, today: @escaping () -> String = { AirDate.today() }) {
        self.context = context
        self.watchLog = watchLog
        self.today = today
    }

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// Polls until cancelled. Does nothing (and asks for no permissions) while disabled.
    func run() async {
        while !Task.isCancelled {
            if Self.isEnabled {
                await poll()
            } else if suggestion != nil {
                suggestion = nil
            }
            do {
                try await Task.sleep(for: Self.pollInterval)
            } catch {
                return
            }
        }
    }

    func poll() async {
        guard let source = PlaybackSource.source(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else { return }
        switch await runner.run(source) {
        case .title(let title):
            deniedSources.remove(source.name)
            consider(title, from: source.name)
        case .notPermitted:
            deniedSources.insert(source.name)
        case .failed:
            logger.debug("Couldn't read the front item of \(source.name, privacy: .public)")
        }
    }

    /// Parses `rawTitle` and, if it names an unwatched library episode, offers it.
    func consider(_ rawTitle: String, from sourceName: String) {
        guard let parsed = PlaybackTitleParser.parse(rawTitle) else { return }
        let titles = (try? context.fetch(FetchDescriptor<Title>())) ?? []
        let today = today()
        let candidates = titles
            .filter { $0.kind == .show && Self.detectableStatuses.contains($0.status) }
            .map { PlaybackCandidate(key: TitleKey($0), names: [$0.name, $0.originalName], progress: $0.progress(today: today)) }
        guard let match = PlaybackMatcher.match(parsed, in: candidates),
              let title = titles.first(where: { TitleKey($0) == match.key })
        else { return }

        let offer = PlaybackSuggestion(key: match.key, titleName: title.name, episode: match.episode, sourceName: sourceName)
        guard !handled.contains(offer.id), offer != suggestion else { return }
        suggestion = offer
    }

    /// Logs the suggested episode (one undo step, like any log) and clears the offer.
    func logSuggestion(undoManager: UndoManager?) {
        guard let suggestion else { return }
        handled.insert(suggestion.id)
        self.suggestion = nil
        guard let title = try? TitleRepository.find(tmdbId: suggestion.key.tmdbId, kind: suggestion.key.kind, in: context) else { return }
        watchLog.log(suggestion.episode, of: title, undoManager: undoManager)
    }

    func dismissSuggestion() {
        guard let suggestion else { return }
        handled.insert(suggestion.id)
        self.suggestion = nil
    }

    /// Shows worth matching: anything not finished or abandoned.
    static let detectableStatuses: Set<ListStatus> = [.watching, .caughtUp, .planToWatch, .onHold]
}
