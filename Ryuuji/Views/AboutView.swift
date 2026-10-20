import SwiftUI

/// About / Settings screen with the TMDB attribution required by its terms.
struct AboutView: View {
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @AppStorage(PlaybackDetector.enabledKey) private var detectPlayback = false
    @Environment(PlaybackDetector.self) private var detector
    @Environment(AppServices.self) private var services
    
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text("Ryuuji")
                    .font(.largeTitle.bold())
                Text(version)
                    .foregroundStyle(.secondary)
                Text("Track the shows, movies, and anime you watch.")
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(spacing: 10) {
                Image("TMDBLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 150)
                    .accessibilityLabel("The Movie Database (TMDB)")
                Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Link("themoviedb.org", destination: URL(string: "https://www.themoviedb.org")!)
            }

            JustWatchAttribution(style: .about)

            Divider()
            
            VStack(spacing: 10) {
                Text("Settings")
                    .font(.headline)
                Toggle("Show menu bar extra", isOn: $showMenuBarExtra)
                    .help("Show Up Next in the menu bar for quick logging")
                Toggle("Detect playback", isOn: $detectPlayback)
                    .help("Suggest logging the episode playing in a browser or player")
                Text("When on, Ryuuji reads the title of the front tab in Safari, Chrome, Arc, Brave or Edge, or the item playing in VLC or QuickTime, and offers to log a matching episode. macOS asks once per app. Nothing is logged without your click. Netflix, Disney+ and Max don't show episode names in tab titles, so they can't be detected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if detectPlayback, !detector.deniedSources.isEmpty {
                    Label(
                        "No access to \(detector.deniedSources.sorted().formatted(.list(type: .and))). Allow it in System Settings › Privacy & Security › Automation.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            let hasToken = services.credentials.source != .none
            Label(
                hasToken ? "TMDB token configured." : "No TMDB token yet. Add yours in Settings › TMDB.",
                systemImage: hasToken ? "checkmark.seal" : "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(hasToken ? Color.secondary : .orange)
        }
        .padding(28)
        .frame(width: 400)
    }
}
