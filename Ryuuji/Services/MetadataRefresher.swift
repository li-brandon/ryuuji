import Foundation
import SwiftData
import os

nonisolated struct RefreshReport: Sendable, Equatable {
    var refreshed = 0
    var failed = 0
}

/// Re-fetches TMDB metadata off the main actor and applies refresh status rules (design D8).
@ModelActor
actor MetadataRefresher {
    nonisolated static let maxConcurrentRequests = 4
    nonisolated static let staleInterval: TimeInterval = 7 * 24 * 60 * 60
    nonisolated static let providerStaleInterval: TimeInterval = 24 * 60 * 60

    private static let logger = Logger(subsystem: "moe.ryuuji.Ryuuji", category: "refresh")

    /// The region of the most recent provider refresh request. Provider refreshes overlap
    /// while fetching, so results for any other region are superseded and dropped rather
    /// than overwriting the single-region cache.
    private var currentProviderRegion: String?

    /// Refreshes every title due under the title-metadata spec: shows that aren't Ended or
    /// Canceled, plus shows not refreshed in 7 days (or never, or with unreadable cache).
    /// Then refreshes provider data for every title, movie or show, whose cache is due.
    /// The returned report counts metadata only.
    func refreshDue(
        client: any TMDBClient,
        region: String = WhereToWatch.defaultRegion,
        now: Date = .now,
        today: String = AirDate.today()
    ) async -> RefreshReport {
        let titles = (try? modelContext.fetch(FetchDescriptor<Title>())) ?? []
        let due = titles.filter { Self.isDue($0, now: now) }.map(TitleKey.init)
        let report = await refresh(due, client: client, now: now, today: today)
        await refreshDueProviders(client: client, region: region, now: now)
        return report
    }

    /// Refreshes provider data for every title whose cache is due in `region`, e.g. right
    /// after the region setting changes.
    @discardableResult
    func refreshDueProviders(client: any TMDBClient, region: String, now: Date = .now) async -> RefreshReport {
        // Claim the region before filtering, so even a pass with nothing due supersedes
        // in-flight fetches for another region.
        currentProviderRegion = region
        let titles = (try? modelContext.fetch(FetchDescriptor<Title>())) ?? []
        let due = titles.filter { Self.isProviderDue($0, region: region, now: now) }.map(TitleKey.init)
        return await refreshProviders(due, client: client, region: region, now: now)
    }

    /// Re-fetches provider data for specific titles. A failure keeps that title's cache.
    @discardableResult
    func refreshProviders(_ keys: [TitleKey], client: any TMDBClient, region: String, now: Date = .now) async -> RefreshReport {
        currentProviderRegion = region
        guard !keys.isEmpty else { return RefreshReport() }
        let results = await Self.fetchAll(keys) { try await client.watchProviders(for: $0, region: region) }
        guard currentProviderRegion == region else {
            Self.logger.info("Dropped provider results for \(region, privacy: .public): region changed while fetching")
            return RefreshReport()
        }

        var report = RefreshReport()
        for (key, result) in results {
            switch result {
            case .success(var data):
                guard let title = try? TitleRepository.find(tmdbId: key.tmdbId, kind: key.kind, in: modelContext) else { continue }
                data.fetchedAt = now
                title.setWatchProviders(data)
                report.refreshed += 1
            case .failure(let error):
                Self.logger.error("Provider refresh failed for \(key.kind.rawValue, privacy: .public) \(key.tmdbId): \(error.localizedDescription, privacy: .public)")
                report.failed += 1
            }
        }
        do {
            try modelContext.save()
        } catch {
            Self.logger.error("Provider save failed: \(error.localizedDescription, privacy: .public)")
        }
        Self.logger.info("Provider refresh finished (\(region, privacy: .public)): \(report.refreshed) refreshed, \(report.failed) failed")
        return report
    }

    /// Refreshes specific titles, e.g. from the detail view's Refresh action.
    func refresh(_ keys: [TitleKey], client: any TMDBClient, now: Date = .now, today: String = AirDate.today()) async -> RefreshReport {
        guard !keys.isEmpty else { return RefreshReport() }
        let results = await Self.fetchAll(keys) { try await client.metadata(for: $0) }

        var report = RefreshReport()
        for (key, result) in results {
            switch result {
            case .success(let metadata):
                guard let title = try? TitleRepository.find(tmdbId: key.tmdbId, kind: key.kind, in: modelContext) else { continue }
                TitleMapper.apply(metadata, to: title)
                title.lastRefreshedAt = now
                title.status = StatusEngine.status(
                    after: .refresh,
                    current: title.status,
                    kind: title.kind,
                    progress: title.progress(today: today),
                    showStatus: title.showStatus
                )
                report.refreshed += 1
            case .failure(let error):
                Self.logger.error("Refresh failed for \(key.kind.rawValue, privacy: .public) \(key.tmdbId): \(error.localizedDescription, privacy: .public)")
                report.failed += 1
            }
        }
        do {
            try modelContext.save()
        } catch {
            Self.logger.error("Refresh save failed: \(error.localizedDescription, privacy: .public)")
        }
        Self.logger.info("Refresh finished: \(report.refreshed) refreshed, \(report.failed) failed")
        return report
    }

    nonisolated static func isDue(_ title: Title, now: Date) -> Bool {
        guard title.kind == .show else { return false }
        if !title.showStatus.isFinished || title.needsEpisodeRefresh { return true }
        guard let last = title.lastRefreshedAt else { return true }
        return now.timeIntervalSince(last) >= staleInterval
    }

    /// Provider data is due when missing, unreadable, for another region, or a day old.
    nonisolated static func isProviderDue(_ title: Title, region: String, now: Date) -> Bool {
        guard let data = title.watchProviders, data.region == region else { return true }
        return now.timeIntervalSince(data.fetchedAt) >= providerStaleInterval
    }

    /// Fetches with at most `maxConcurrentRequests` requests in flight.
    private nonisolated static func fetchAll<Value: Sendable>(
        _ keys: [TitleKey],
        fetch: @escaping @Sendable (TitleKey) async throws -> Value
    ) async -> [(TitleKey, Result<Value, Error>)] {
        await withTaskGroup(of: (TitleKey, Result<Value, Error>).self) { group in
            var pending = keys[...]
            var results: [(TitleKey, Result<Value, Error>)] = []

            func startNext() {
                guard let key = pending.popFirst() else { return }
                group.addTask {
                    do {
                        return (key, .success(try await fetch(key)))
                    } catch {
                        return (key, .failure(error))
                    }
                }
            }

            for _ in 0..<maxConcurrentRequests { startNext() }
            for await result in group {
                results.append(result)
                startNext()
            }
            return results
        }
    }
}
