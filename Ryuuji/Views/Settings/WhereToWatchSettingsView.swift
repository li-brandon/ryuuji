import SwiftUI

/// Settings tab for the region and My services (where-to-watch spec). The service list is
/// TMDB's provider catalog for the region, cached per region so it works offline.
struct WhereToWatchSettingsView: View {
    @Environment(AppServices.self) private var services
    @AppStorage(WhereToWatch.regionKey) private var region = WhereToWatch.defaultRegion
    @AppStorage(WhereToWatch.myServicesKey) private var myServicesRaw = ""

    @State private var catalog: [ProviderInfo] = []
    @State private var loadFailed = false
    @State private var isLoading = false
    @State private var search = ""
    /// Identifies the newest catalog load; older loads (a previous region, an earlier Retry)
    /// must not touch the list, error, or loading state when they finish.
    @State private var loadID = UUID()

    private var myServices: Set<Int> { WhereToWatch.decodeServices(myServicesRaw) }

    private var filtered: [ProviderInfo] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? catalog : catalog.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Region", selection: $region) {
                ForEach(WhereToWatch.regions, id: \.self) { code in
                    Text("\(WhereToWatch.regionName(code)) (\(code))").tag(code)
                }
            }
            .fixedSize()

            VStack(alignment: .leading, spacing: 4) {
                Text("My services").font(.headline)
                Text(myServices.isEmpty
                     ? "Pick the services you subscribe to. Titles show badges only for these."
                     : "\(myServices.count) selected. Titles show badges only for these.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            TextField("Search services", text: $search)
                .textFieldStyle(.roundedBorder)

            serviceList
                .frame(height: 280)

            JustWatchAttribution(style: .serviceList)
        }
        .padding(20)
        .frame(width: 400)
        .task(id: region) { await loadCatalog() }
        .onChange(of: region) { _, newRegion in
            Task { await services.regionChanged(to: newRegion) }
        }
    }

    @ViewBuilder
    private var serviceList: some View {
        if catalog.isEmpty {
            VStack(spacing: 8) {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else if loadFailed {
                    Label("Couldn't load services from TMDB.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Button("Retry") { Task { await loadCatalog() } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        } else {
            List(filtered) { provider in
                Toggle(isOn: binding(for: provider.id)) {
                    HStack(spacing: 8) {
                        ProviderBadgeView(provider: provider, size: .small)
                        Text(provider.name)
                    }
                }
                .toggleStyle(.checkbox)
            }
            .listStyle(.bordered)
            .overlay {
                if filtered.isEmpty {
                    Text("No services match “\(search)”.").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func binding(for id: Int) -> Binding<Bool> {
        Binding(
            get: { myServices.contains(id) },
            set: { isOn in
                var ids = myServices
                if isOn { ids.insert(id) } else { ids.remove(id) }
                myServicesRaw = WhereToWatch.encodeServices(ids)
            }
        )
    }

    /// Shows the cached catalog at once, then replaces it with a fresh one when TMDB answers.
    private func loadCatalog() async {
        let id = UUID()
        loadID = id
        let region = region
        catalog = ProviderCatalogCache.load(region: region) ?? []
        loadFailed = false
        isLoading = true
        let result: Result<[ProviderInfo], Error>
        do {
            result = .success(try await services.client.providerCatalog(region: region))
        } catch {
            result = .failure(error)
        }
        guard id == loadID, !Task.isCancelled else { return }
        isLoading = false
        switch result {
        case .success(let fresh):
            catalog = fresh
            ProviderCatalogCache.save(fresh, region: region)
        case .failure:
            loadFailed = catalog.isEmpty
        }
    }
}

/// The last successful provider catalog per region, in UserDefaults.
nonisolated enum ProviderCatalogCache {
    static func key(_ region: String) -> String { "providerCatalog.\(region)" }

    static func load(region: String, defaults: UserDefaults = .standard) -> [ProviderInfo]? {
        guard let data = defaults.data(forKey: key(region)) else { return nil }
        return try? JSONDecoder().decode([ProviderInfo].self, from: data)
    }

    static func save(_ catalog: [ProviderInfo], region: String, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(catalog) else { return }
        defaults.set(data, forKey: key(region))
    }
}
