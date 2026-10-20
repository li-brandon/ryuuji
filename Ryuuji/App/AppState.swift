import Foundation
import Observation
import SwiftData

enum SidebarItem: Hashable, CaseIterable {
    case upNext
    case library
    case history
    case stats
    case seasonal

    var label: String {
        switch self {
        case .upNext: "Up Next"
        case .library: "Library"
        case .history: "History"
        case .stats: "Stats"
        case .seasonal: "Seasonal"
        }
    }

    var systemImage: String {
        switch self {
        case .upNext: "play.square.stack"
        case .library: "books.vertical"
        case .history: "clock.arrow.circlepath"
        case .stats: "chart.bar.xaxis"
        case .seasonal: "calendar"
        }
    }
}

/// Navigation value for a title's detail view.
struct TitleRoute: Hashable {
    var key: TitleKey
}

/// Window-level UI state.
@Observable
final class AppState {
    var sidebar: SidebarItem? = .upNext {
        didSet { if oldValue != sidebar { path = [] } }
    }
    var path: [TitleRoute] = []
    var isQuickAddPresented = false
    /// Text to pre-fill the next time quick add opens (debug launch flag only).
    var quickAddSeedQuery: String?
    /// The main window's undo manager, so logs from the menu bar extra undo with ⌘Z in the
    /// main window. Nil while the main window is closed.
    @ObservationIgnored weak var mainUndoManager: UndoManager?
    /// App-owned undo stack for menu bar logs made while the main window is closed, so they
    /// stay undoable from the menu bar extra.
    @ObservationIgnored let menuBarUndoManager = UndoManager()

    /// Where menu bar logs register undo: the main window's stack when it is open, otherwise
    /// the app-owned fallback.
    var menuBarLogUndoManager: UndoManager { mainUndoManager ?? menuBarUndoManager }

    func open(_ title: Title) {
        path = [TitleRoute(key: TitleKey(title))]
    }
}

/// Long-lived services shared by every view.
@Observable
final class AppServices {
    let container: ModelContainer
    let client: any TMDBClient
    let credentials: TMDBCredentials
    let watchLog: WatchLogService
    let adder: TitleAdder
    let refresher: MetadataRefresher
    let scheduler: RefreshScheduler
    let detector: PlaybackDetector

    init(container: ModelContainer, client: any TMDBClient, credentials: TMDBCredentials) {
        self.container = container
        self.client = client
        self.credentials = credentials
        let watchLog = WatchLogService(context: container.mainContext)
        self.watchLog = watchLog
        self.adder = TitleAdder(context: container.mainContext, client: client, watchLog: watchLog)
        let refresher = MetadataRefresher(modelContainer: container)
        self.refresher = refresher
        self.scheduler = RefreshScheduler(refresher: refresher, client: client)
        self.detector = PlaybackDetector(context: container.mainContext, watchLog: watchLog)
    }

    /// Refreshes one title on demand from its detail view, provider data included. The
    /// report counts metadata only; a failed provider fetch keeps the cached providers.
    func refresh(_ key: TitleKey) async -> RefreshReport {
        let report = await refresher.refresh([key], client: client)
        await refreshProviders(key)
        return report
    }

    /// Fetches one title's provider data, e.g. right after it is added.
    func refreshProviders(_ key: TitleKey) async {
        await refresher.refreshProviders([key], client: client, region: WhereToWatch.region(in: .standard))
    }

    /// Fetches provider data for the new region right away, after the region setting changes.
    func regionChanged(to region: String) async {
        await refresher.refreshDueProviders(client: client, region: region)
    }
}
