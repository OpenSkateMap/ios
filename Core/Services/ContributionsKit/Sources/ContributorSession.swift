public import CoreLocation
public import Foundation
public import Observation
import os
public import SpotModelKit
public import SQLiteData

// MARK: - ContributorSession

/// The account's points and weeks, its spot checks and its curator application. The only writer of
/// `contributor_stats`, `celebration_mark`, `my_spot_check` and `curator_application_sent`; stats are read
/// cache-first, the last answer stored per account, so Contribute shows them at once after a kill.
@MainActor
@Observable
public final class ContributorSession {

    // MARK: Static Properties

    /// A spot asks to be checked again a week after your last check of it.
    public nonisolated static let checkInterval: TimeInterval = 7 * 24 * 60 * 60
    /// The server's "at the spot": within 150 m, with a fix accurate to 100 m.
    public nonisolated static let checkRadius: CLLocationDistance = 150
    public nonisolated static let checkAccuracy: CLLocationAccuracy = 100

    private nonisolated static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "contributor")

    // MARK: Computed Properties

    public var stats: ContributorStats? {
        storedStats
    }

    public var curatorApplication: CuratorApplicationSent? {
        storedApplication
    }

    // MARK: Properties

    @ObservationIgnored @FetchOne private var storedStats: ContributorStats?
    @ObservationIgnored @FetchOne private var storedApplication: CuratorApplicationSent?
    @ObservationIgnored @FetchOne private var historyStamp: HistoryStamp?
    @ObservationIgnored private let api: ContributorAPIManager
    @ObservationIgnored private let database: any DatabaseWriter
    @ObservationIgnored private let accountID: String?
    @ObservationIgnored private let timeZone: @Sendable () -> TimeZone
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let refreshHistory: @MainActor () async -> Void
    @ObservationIgnored private var refreshing: Task<Bool, Never>?
    @ObservationIgnored private var watchingHistory: Task<Void, Never>?

    // MARK: Lifecycle

    /// `refreshHistory` brings a knobbed or gone check's edit into the history.
    public init(api: ContributorAPIManager,
                database: any DatabaseWriter,
                accountID: String?,
                timeZone: @escaping @Sendable () -> TimeZone = { .current },
                now: @escaping @Sendable () -> Date = { Date() },
                refreshHistory: @escaping @MainActor () async -> Void) {
        self.api = api
        self.database = database
        self.accountID = accountID
        self.timeZone = timeZone
        self.now = now
        self.refreshHistory = refreshHistory
        let id = accountID ?? ""
        _storedStats = FetchOne(wrappedValue: nil, ContributorStats.where { $0.id.eq(id) }, database: database)
        _storedApplication = FetchOne(wrappedValue: nil, CuratorApplicationSent.where { $0.id.eq(id) }, database: database)
        _historyStamp = FetchOne(wrappedValue: nil, HistoryStamp.request, database: database)
    }

    isolated deinit {
        watchingHistory?.cancel()
        refreshing?.cancel()
    }

    // MARK: Static Functions

    public nonisolated static func isAtSpot(_ fix: CLLocation, latitude: Double, longitude: Double) -> Bool {
        fix.horizontalAccuracy >= 0
            && fix.horizontalAccuracy <= checkAccuracy
            && fix.distance(from: CLLocation(latitude: latitude, longitude: longitude)) <= checkRadius
    }

    /// For an ended account: the next one on this device starts with nothing.
    public nonisolated static func reset(_ database: any DatabaseWriter) async {
        do {
            try await database.write { db in
                try ContributorStats.delete().execute(db)
                try CelebrationMark.delete().execute(db)
                try MySpotCheck.delete().execute(db)
                try CuratorApplicationSent.delete().execute(db)
            }
        } catch {
            logger.error("Contributor data wasn't cleared: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    // MARK: Functions

    /// Refreshes the stats now and whenever the history changes (a send landing, a pull, a curator's decision).
    public func start() {
        guard watchingHistory == nil else {
            return
        }
        watchingHistory = Task { [weak self] in
            for await _ in Observations({ [weak self] in self?.historyStamp }) {
                guard let self, !Task.isCancelled else {
                    return
                }
                await refresh()
            }
        }
    }

    /// Joins a refresh already running; false when the answer didn't come back (the stored one stays).
    @discardableResult
    public func refresh() async -> Bool {
        if let refreshing {
            return await refreshing.value
        }
        guard let accountID else {
            return false
        }
        let task = Task { [api, database, timeZone] in
            do {
                let stats = try await api.stats(accountID, timeZone().identifier)
                try await database.write { db in
                    try ContributorStats.upsert { stats }.execute(db)
                }
                return true
            } catch {
                Self.logger.notice("Stats didn't load: \(String(describing: type(of: error)), privacy: .public)")
                return false
            }
        }
        refreshing = task
        let refreshed = await task.value
        refreshing = nil
        return refreshed
    }

    /// Ask "Still skateable?" only at the spot, and not again within a week of your own last check of it.
    public func shouldAskForCheck(_ spotID: String, latitude: Double, longitude: Double, fix: CLLocation) async -> Bool {
        guard Self.isAtSpot(fix, latitude: latitude, longitude: longitude) else {
            return false
        }
        return await !hasCheckedRecently(spotID)
    }

    /// Whether the person checked `spotID` within the last week, on this device.
    public func hasCheckedRecently(_ spotID: String) async -> Bool {
        let since = now().addingTimeInterval(-Self.checkInterval)
        do {
            return try await database.read { db in
                try MySpotCheck.where { $0.spotID.eq(spotID) && $0.checkedAt.gt(since) }.fetchCount(db) > 0
            }
        } catch {
            return false
        }
    }

    /// Sends a check with the fix it was made at and remembers it; a knobbed or gone report's edit lands in the history.
    public func check(_ spotID: String, answer: SpotCheckAnswer, at fix: CLLocation?) async throws -> SpotCheckResult {
        let location = fix.map {
            SpotCheckLocation(
                latitude: $0.coordinate.latitude,
                longitude: $0.coordinate.longitude,
                accuracy: $0.horizontalAccuracy,
            )
        }
        let result = try await api.check(spotID, answer, location)
        let check = MySpotCheck(spotID: spotID, answer: answer.rawValue, checkedAt: now())
        try await database.write { db in
            try MySpotCheck.upsert { check }.execute(db)
        }
        if result.editID != nil {
            await refreshHistory()
        }
        await refresh()
        return result
    }

    public func applyToCurate(cityID: String, cityName: String, note: String) async throws {
        guard let accountID else {
            return
        }
        try await api.applyToCurate(cityID, note)
        let sent = CuratorApplicationSent(id: accountID, cityID: cityID, cityName: cityName, sentAt: now())
        try await database.write { db in
            try CuratorApplicationSent.upsert { sent }.execute(db)
        }
    }

    /// What's been announced to this account; nil before anything was.
    public func celebrationMark() async -> CelebrationMark? {
        guard let accountID else {
            return nil
        }
        return try? await database.read { db in try CelebrationMark.find(accountID).fetchOne(db) }
    }

    public func saveCelebrationMark(_ mark: CelebrationMark) async {
        do {
            try await database.write { db in
                try CelebrationMark.upsert { mark }.execute(db)
            }
        } catch {
            Self.logger.error("The celebration mark wasn't saved: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Once the account curates, its application is answered.
    public func forgetCuratorApplication() async {
        guard let accountID else {
            return
        }
        try? await database.write { db in
            try CuratorApplicationSent.find(accountID).delete().execute(db)
        }
    }
}

// MARK: - HistoryStamp

/// Moves whenever a history row is added, changed or removed.
@Selection
struct HistoryStamp: Equatable, Sendable {
    static var request: some Statement<HistoryStamp> {
        MySubmission.select { HistoryStamp.Columns(count: $0.id.count(), updatedAt: $0.updatedAt.max()) }
    }

    let count: Int
    let updatedAt: Date?
}
