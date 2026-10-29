import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@main
struct RyuujiApp: App {
    @State private var services: AppServices
    @State private var appState: AppState
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true

    init() {
        // Keep posters available offline after first load (design D10).
        URLCache.shared = URLCache(memoryCapacity: 50 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024)

        let container: ModelContainer
        do {
            container = try RyuujiStore.makeContainer(inMemory: DebugLaunch.inMemoryStore, storeURL: DebugLaunch.storeURL)
        } catch {
            fatalError("Could not open the Ryuuji store: \(error)")
        }
        DebugLaunch.seedIfRequested(container.mainContext)
        let appState = AppState()
        DebugLaunch.configure(appState)
        _appState = State(initialValue: appState)
        let credentials = TMDBCredentials()
        AppConfig.logTokenSource(credentials.source)
        let client = LiveTMDBClient(token: { credentials.token })
        _services = State(initialValue: AppServices(container: container, client: client, credentials: credentials))
    }

    var body: some Scene {
        Window("Ryuuji", id: "main") {
            ContentView()
                .environment(appState)
                .environment(services)
                .environment(services.watchLog)
                .environment(services.detector)
                .task { await services.scheduler.run() }
                .task { await services.detector.run() }
        }
        .modelContainer(services.container)
        .defaultSize(width: 1100, height: 720)
        .commands {
            RyuujiCommands(appState: appState)
            CommandGroup(after: .saveItem) {
                Button("Export Library…", action: exportLibrary)
            }
        }

        Window("About Ryuuji", id: "about") {
            AboutView()
                .environment(services)
                .environment(services.detector)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        Settings {
            TabView {
                Tab("TMDB", systemImage: "key") {
                    TMDBSettingsView()
                }
                Tab("Where to Watch", systemImage: "play.tv") {
                    WhereToWatchSettingsView()
                }
                Tab("About", systemImage: "info.circle") {
                    AboutView()
                }
            }
            .environment(services)
            .environment(services.detector)
        }

        MenuBarExtra("Ryuuji", systemImage: "play.square.stack", isInserted: $showMenuBarExtra) {
            MenuBarExtraContent()
                .environment(appState)
                .environment(services.watchLog)
                .environment(services.detector)
        }
        .menuBarExtraStyle(.window)
        .modelContainer(services.container)
    }

    private func exportLibrary() {
        let panel = NSSavePanel()
        let now = Date.now
        panel.nameFieldStringValue = "ryuuji-library-\(String(ISO8601DateFormatter().string(from: now).prefix(10))).json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let titles = try services.container.mainContext.fetch(FetchDescriptor<Title>())
            let result = try LibraryExporter.exportData(titles: titles, exportedAt: now)
            try result.data.write(to: url, options: .atomic)
            var summary = "Exported \(result.titleCount) titles and \(result.eventCount) watch events."
            if result.mergedDuplicateTitles > 0 {
                summary += "\nMerged \(result.mergedDuplicateTitles) duplicate titles."
            }
            if result.unreadableEpisodeCaches > 0 || result.unreadableProviderCaches > 0 {
                summary += "\nUnreadable caches: \(result.unreadableEpisodeCaches) episode, \(result.unreadableProviderCaches) provider."
            }
            for conflict in result.conflicts {
                summary += "\n\(conflict.titleName) (\(conflict.kind.rawValue) \(conflict.tmdbId)): "
                    + "\(conflict.field.rawValue) kept \(conflict.keptValue), also "
                    + conflict.otherValues.joined(separator: ", ")
            }
            let alert = NSAlert()
            alert.messageText = "Library Exported"
            alert.informativeText = summary
            alert.runModal()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could Not Export Library"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
}

struct RyuujiCommands: Commands {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Ryuuji") { openWindow(id: "about") }
        }
        CommandGroup(replacing: .newItem) {
            Button("Add Title…") { appState.isQuickAddPresented = true }
                .keyboardShortcut("k")
        }
        CommandMenu("Go") {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                Button(item.label) { appState.sidebar = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
            }
        }
    }
}
