public import Foundation
import os
import SpotModelKit
public import SQLiteData

public actor DetailFetcher {

    // MARK: Static Properties

    private static let debounceDelay = Duration.milliseconds(150)
    private static let batchSize = 100
    private static let maxBatchesInFlight = 3
    private static let freshness: TimeInterval = 5 * 60
    private static let retryAfter: TimeInterval = 20

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "details")

    // MARK: Properties

    private let api: SpotsAPIManager
    private let engine: SpotSyncEngine
    private let database: any DatabaseReader
    private let clock: any Clock<Duration>
    private let now: @Sendable () -> Date

    private var selected: String?
    private var visible = [String]()
    /// Ids a running `load(_:)` waits on (library matches), after the selected and visible ones.
    private var wanted = [String]()
    /// The request each id is waiting on.
    private var inFlight = [String: Task<Void, Never>]()
    private var restingUntil = [String: Date]()
    private var failed = Set<String>()
    private var debounce: Task<Void, Never>?
    private var flushing: Task<Void, Never>?
    private var demandChangedWhileFlushing = false

    // MARK: Lifecycle

    public init(api: SpotsAPIManager,
                engine: SpotSyncEngine,
                database: any DatabaseReader,
                clock: any Clock<Duration> = ContinuousClock(),
                now: @escaping @Sendable () -> Date = Date.init) {
        self.api = api
        self.engine = engine
        self.database = database
        self.clock = clock
        self.now = now
    }

    // MARK: Static Functions

    static func needingFetch(_ ids: [String], in database: any DatabaseReader, freshAfter: Date) async throws -> [String] {
        try await database.read { db in
            let versions = try Dictionary(
                SpotIndex.where { $0.id.in(ids) }.select { ($0.id, $0.version) }.fetchAll(db),
                uniquingKeysWith: { first, _ in first },
            )
            let details = try Dictionary(
                SpotDetail.where { $0.id.in(ids) }.select { ($0.id, $0.fetchedAt, $0.version) }.fetchAll(db)
                    .map { ($0, ($1, $2)) },
                uniquingKeysWith: { first, _ in first },
            )
            return ids.filter { id in
                guard let version = versions[id] else {
                    return false
                }
                guard let (fetchedAt, storedVersion) = details[id] else {
                    return true
                }
                return fetchedAt < freshAfter || storedVersion < version
            }
        }
    }

    // MARK: Functions

    public func show(_ ids: [String]) {
        visible = ids
        debounce?.cancel()
        debounce = Task { [clock] in
            do {
                try await clock.sleep(for: Self.debounceDelay)
            } catch {
                return
            }
            await flush()
        }
    }

    /// Asks for the selected spot on its own, so it never waits for the visible ones; true when its details couldn't be
    /// fetched. Retrying skips the pause after a failure.
    @discardableResult
    public func select(_ id: String?, retrying: Bool = false) async -> Bool {
        selected = id
        guard let id else {
            return false
        }
        if retrying {
            restingUntil[id] = nil
        }
        // INVARIANT: One already asked for is looked at again once answered: the answer may be older than the index.
        await inFlight[id]?.value
        if canFetch(id), await needed(among: [id]) == [id], inFlight[id] == nil {
            start([id])
        }
        await inFlight[id]?.value
        return failed.contains(id)
    }

    /// A one-off: returns once these are fetched or failed, and later passes don't ask for them again. Cancelled, it
    /// returns at once and stops asking for them.
    public func load(_ ids: [String]) async {
        guard !Task.isCancelled else {
            return
        }
        wanted = ids
        let (flushed, finish) = AsyncStream<Never>.makeStream()
        Task {
            await flush()
            finish.finish()
        }
        for await _ in flushed { }
        if wanted == ids {
            wanted = []
        }
    }

    public func refresh() async {
        await flush()
    }

    func flush() async {
        if let flushing {
            demandChangedWhileFlushing = true
            await flushing.value
            return
        }
        let task = Task {
            repeat {
                demandChangedWhileFlushing = false
                await fetchNeeded()
            } while demandChangedWhileFlushing
        }
        flushing = task
        await task.value
        flushing = nil
    }

    private func fetchNeeded() async {
        var seen = Set<String>()
        let demand = ([selected].compactMap(\.self) + visible + wanted).filter { seen.insert($0).inserted }
        // INVARIANT: One already asked for is waited for, then looked at again: its answer may be older than the index.
        var asked = demand.compactMap { inFlight[$0] }
        let needed = await needed(among: demand.filter(canFetch))
        let batches = stride(from: 0, to: needed.count, by: Self.batchSize).map {
            Array(needed[$0..<min($0 + Self.batchSize, needed.count)])
        }
        await withTaskGroup(of: Void.self) { group in
            var running = 0
            for batch in batches {
                if running == Self.maxBatchesInFlight {
                    await group.next()
                    running -= 1
                }
                // INVARIANT: Checked again after each wait: one of these may have been selected and asked for since.
                asked += batch.compactMap { inFlight[$0] }
                let batch = batch.filter { inFlight[$0] == nil }
                guard !batch.isEmpty else {
                    continue
                }
                let request = start(batch)
                group.addTask { await request.value }
                running += 1
            }
        }
        for request in asked {
            await request.value
            demandChangedWhileFlushing = true
        }
    }

    private func canFetch(_ id: String) -> Bool {
        inFlight[id] == nil && (restingUntil[id] ?? .distantPast) <= now()
    }

    private func needed(among ids: [String]) async -> [String] {
        guard !ids.isEmpty else {
            return []
        }
        do {
            return try await Self.needingFetch(ids, in: database, freshAfter: now().addingTimeInterval(-Self.freshness))
        } catch {
            Self.logger.error("Reading detail freshness failed: \(String(describing: type(of: error)), privacy: .public)")
            return []
        }
    }

    @discardableResult
    private func start(_ batch: [String]) -> Task<Void, Never> {
        let request = Task { await fetch(batch) }
        for id in batch {
            inFlight[id] = request
        }
        return request
    }

    private func fetch(_ batch: [String]) async {
        let stamp = await engine.detailStamp()
        do {
            let page = try await api.details(batch)
            try await engine.applyDetails(page, requestedAt: stamp)
            rest(page.missing)
            failed.subtract(batch)
        } catch {
            Self.logger.notice("Fetching \(batch.count) details failed: \(String(describing: type(of: error)), privacy: .public)")
            rest(batch)
            failed.formUnion(batch)
        }
        for id in batch {
            inFlight[id] = nil
        }
    }

    private func rest(_ ids: [String]) {
        let until = now().addingTimeInterval(Self.retryAfter)
        for id in ids {
            restingUntil[id] = until
        }
    }

}
