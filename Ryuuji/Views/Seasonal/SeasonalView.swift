import SwiftData
import SwiftUI

/// The current anime season's TV premieres, for browsing and adding (LIB-294).
struct SeasonalView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.undoManager) private var undoManager
    @Query private var titles: [Title]

    @State private var season = AnimeSeason.current()
    @State private var phase: Phase = .loading
    @State private var adding: Set<SearchItem.ID> = []
    @State private var addError: String?

    enum Phase {
        case loading
        case loaded([SearchItem])
        case failed(String)
    }

    /// Status of every show already in the list, by TMDB key.
    private var inList: [TitleKey: ListStatus] {
        Dictionary(titles.map { (TitleKey($0), $0.status) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        content
            .navigationTitle("Seasonal")
            .navigationSubtitle(season.label)
            .toolbar { seasonSwitcher }
            .task(id: season) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Loading \(season.label)…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load \(season.label)", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await load() } }
            }
        case .loaded(let items) where items.isEmpty:
            ContentUnavailableView(
                "No Anime Found",
                systemImage: "calendar",
                description: Text("TMDB lists no TV anime premiering in \(season.label) yet.")
            )
        case .loaded(let items):
            grid(items)
        }
    }

    private func grid(_ items: [SearchItem]) -> some View {
        let inList = inList
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let addError {
                    Label(addError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18, alignment: .top)], spacing: 22) {
                    ForEach(items) { item in
                        SeasonalCard(
                            item: item,
                            status: inList[item.key],
                            isAdding: adding.contains(item.id),
                            onAdd: { add(item) },
                            onOpen: { appState.path = [TitleRoute(key: item.key)] }
                        )
                    }
                }
            }
            .padding(20)
        }
    }

    @ToolbarContentBuilder
    private var seasonSwitcher: some ToolbarContent {
        ToolbarItemGroup {
            Button("Previous Season", systemImage: "chevron.left") { season = season.previous }
                .help("Show \(season.previous.label)")
            Button("Current Season", systemImage: "calendar") { season = .current() }
                .disabled(season == .current())
                .help("Back to \(AnimeSeason.current().label)")
            Button("Next Season", systemImage: "chevron.right") { season = season.next }
                .help("Show \(season.next.label)")
        }
    }

    private func load() async {
        phase = .loading
        addError = nil
        let season = season
        do {
            let items = try await SeasonalLoader.load(season, client: services.client)
            guard season == self.season else { return }
            phase = .loaded(items)
        } catch is CancellationError {
            // A newer season's load replaced this one.
        } catch {
            guard season == self.season else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func add(_ item: SearchItem) {
        guard !adding.contains(item.id) else { return }
        addError = nil
        adding.insert(item.id)
        Task {
            defer { adding.remove(item.id) }
            do {
                _ = try await services.adder.add(item, status: .planToWatch, undoManager: undoManager)
            } catch {
                addError = "Couldn't add “\(item.name)”: \(error.localizedDescription)"
            }
        }
    }
}

private struct SeasonalCard: View {
    let item: SearchItem
    let status: ListStatus?
    let isAdding: Bool
    let onAdd: () -> Void
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterView(path: item.posterPath, size: .detail, width: 150)
                .overlay(alignment: .topTrailing) { badge.padding(6) }
                .onTapGesture { if status != nil { onOpen() } }
            Text(item.name)
                .font(.callout.weight(.medium))
                .lineLimit(2, reservesSpace: true)
                .help(item.name)
            Text(premiere)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(width: 150, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), premieres \(premiere)\(status.map { ", in list as \($0.label)" } ?? "")")
        .accessibilityAction(named: status == nil ? "Add as Plan to Watch" : "Open") {
            status == nil ? onAdd() : onOpen()
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let status {
            Label("In list", systemImage: "checkmark")
                .font(.caption2.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .foregroundStyle(.white)
                .background(.green.opacity(0.9), in: Capsule())
                .help(status.label)
        } else if isAdding {
            ProgressView()
                .controlSize(.small)
                .padding(5)
                .background(.regularMaterial, in: Circle())
        } else {
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Add as Plan to Watch")
        }
    }

    private var premiere: String {
        AirDate.date(from: item.date)?.formatted(.dateTime.month(.abbreviated).day().year()) ?? "TBA"
    }
}
