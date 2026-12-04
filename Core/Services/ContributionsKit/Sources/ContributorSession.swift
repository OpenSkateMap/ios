public import CoreLocation
public import Foundation
public import LocationKit
public import Observation
import os
public import SpotModelKit
public import SQLiteData
import Synchronization

// MARK: - SpotCheckPrompt

/// "Still skateable?" for one spot: the person is at it now, by `fix`, and hasn't checked it this week.
public struct SpotCheckPrompt: Equatable, Sendable {
    public let spotID: String
    public let latitude: Double
    public let longitude: Double
    public let fix: CLLocation

    public init(spotID: String, latitude: Double, longitude: Double, fix: CLLocation) {
        self.spotID = spotID
        self.latitude = latitude
        self.longitude = longitude
        self.fix = fix
    }
}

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
    /// Older than this at send time, the fix is taken again: the person may have walked off.
    public nonisolated static let fixLifetime: TimeInterval = 2 * 60

    private nonisolated static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "contributor")

    // MARK: Computed Properties

    public var stats: ContributorStats? {
        storedStats
    }

    public var curatorApplication: CuratorApplicationSent? {
        storedApplication
    }

    /// This account's spot checks on this device.
    public var checks: [MySpotCheck] {
        storedChecks
    }

    // MARK: Properties

    @ObservationIgnored @FetchOne private var storedStats: ContributorStats?
    @ObservationIgnored @FetchOne private var storedApplication: CuratorApplicationSent?
    @ObservationIgnored @FetchAll private var storedChecks: [MySpotCheck]
    @ObservationIgnored @FetchOne private var historyStamp: HistoryStamp?
    @ObservationIgnored private let api: ContributorAPIManager
    @ObservationIgnored private let database: any DatabaseWriter
    @ObservationIgnored private let accountID: String?
    @ObservationIgnored private let location: LocationManager
    @ObservationIgnored private let timeZone: @Sendable () -> TimeZone
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let refreshHistory: @MainActor () async -> Void
    @ObservationIgnored private let fence = AccountFence()
    @ObservationIgnored private var refreshing: Task<Bool, Never>?
    /// Set by an acknowledged check: the running refresh may have asked before it, so another one follows.
    @ObservationIgnored private var statsStale = false
    @ObservationIgnored private var watchingHistory: Task<Void, Never>?
    @ObservationIgnored private var afterCheck: Task<Void, Never>?

    // MARK: Lifecycle

    /// `refreshHistory` brings a knobbed or gone check's edit into the history.
    public init(api: ContributorAPIManager,
                database: any DatabaseWriter,
                accountID: String?,
                location: LocationManager,
                timeZone: @escaping @Sendable () -> TimeZone = { .current },
                now: @escaping @Sendable () -> Date = { Date() },
                refreshHistory: @escaping @MainActor () async -> Void) {
        self.api = api
        self.database = database
        self.accountID = accountID
        self.location = location
        self.timeZone = timeZone
        self.now = now
        self.refreshHistory = refreshHistory
        _storedStats = FetchOne(
            wrappedValue: nil,
            accountID.map { ContributorStats.find($0) } ?? ContributorStats.none,
            database: database,
        )
        _storedApplication = FetchOne(
            wrappedValue: nil,
            accountID.map { CuratorApplicationSent.find($0) } ?? CuratorApplicationSent.none,
            database: database,
        )
        _storedChecks = FetchAll(
            wrappedValue: [],
            accountID.map { id in MySpotCheck.where { $0.accountID.eq(id) } } ?? MySpotCheck.none,
            database: database,
        )
        _historyStamp = FetchOne(wrappedValue: nil, HistoryStamp.request, database: database)
    }

    isolated deinit {
        watchingHistory?.cancel()
        refreshing?.cancel()
        afterCheck?.cancel()
    }

    // MARK: Static Functions

    public nonisolated static func isRecentCheck(_ checkedAt: Date?, now: Date) -> Bool {
        checkedAt.map { now.timeIntervalSince($0) < checkInterval } ?? false
    }

    public nonisolated static func isAtSpot(_ fix: CLLocation, latitude: Double, longitude: Double) -> Bool {
        fix.horizontalAccuracy >= 0
            && fix.horizontalAccuracy <= checkAccuracy
            && fix.distance(from: CLLocation(latitude: latitude, longitude: longitude)) <= checkRadius
    }

    // MARK: Functions

    /// Refreshes the stats now and whenever the history changes (a send landing, a pull, a curator's decision).
    public func start() {
        guard watchingHistory == nil, !fence.isEnded else {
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

    /// Joins one running, which runs again when a check landed meanwhile; false keeps the stored answer.
    @discardableResult
    public func refresh() async -> Bool {
        if let refreshing {
            return await refreshing.value
        }
        guard let accountID, !fence.isEnded else {
            return false
        }
        let task = Task { [api, database, timeZone, fence] in
            var refreshed = false
            repeat {
                statsStale = false
                do {
                    let stats = try await api.stats(accountID, timeZone().identifier)
                    try await database.write { db in
                        guard !fence.isEnded else {
                            return
                        }
                        try ContributorStats.upsert { stats }.execute(db)
                    }
                    refreshed = !fence.isEnded
                } catch {
                    Self.logger.notice("Stats didn't load: \(String(describing: type(of: error)), privacy: .public)")
                    refreshed = false
                }
            } while statsStale && !Task.isCancelled && !fence.isEnded
            return refreshed
        }
        refreshing = task
        let refreshed = await task.value
        refreshing = nil
        return refreshed
    }

    /// Only once location is allowed (never asking), at the nearest public, standing spot, and not checked this week.
    public func checkPrompt(among spots: [SpotIndex]) async -> SpotCheckPrompt? {
        let candidates = spots.filter(\.isPublicStanding)
        guard !candidates.isEmpty, await location.isAuthorized(), let fix = try? await location.currentFix() else {
            return nil
        }
        let distance = { (spot: SpotIndex) in fix.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude)) }
        guard let nearest = candidates.min(by: { distance($0) < distance($1) }),
              Self.isAtSpot(fix, latitude: nearest.latitude, longitude: nearest.longitude),
              await !hasCheckedRecently(nearest.id) else {
            return nil
        }
        return SpotCheckPrompt(spotID: nearest.id, latitude: nearest.latitude, longitude: nearest.longitude, fix: fix)
    }

    /// Whether this account checked `spotID` within the last week: on this device, or anywhere by its stored details.
    public func hasCheckedRecently(_ spotID: String) async -> Bool {
        guard let accountID else {
            return false
        }
        let since = now().addingTimeInterval(-Self.checkInterval)
        do {
            return try await database.read { db in
                let here = try MySpotCheck
                    .where { $0.spotID.eq(spotID) && $0.accountID.eq(accountID) && $0.checkedAt.gt(since) }
                    .fetchCount(db) > 0
                let anywhere = try SpotDetail
                    .where { $0.id.eq(spotID) && $0.myLastCheckedAt.gt(Date?.some(since)) }
                    .fetchCount(db) > 0
                return here || anywhere
            }
        } catch {
            Self.logger.notice("Checks didn't read: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    /// Once the server has it, a local write failing is only logged, so a retry never sends it twice.
    public func check(_ prompt: SpotCheckPrompt, answer: SpotCheckAnswer) async throws -> SpotCheckResult {
        guard let accountID, !fence.isEnded else {
            throw CancellationError()
        }
        let result = try await api.check(prompt.spotID, answer, await onSiteLocation(for: prompt))
        let check = MySpotCheck(spotID: prompt.spotID, accountID: accountID, answer: answer, checkedAt: now())
        do {
            try await database.write { [fence] db in
                guard !fence.isEnded else {
                    return
                }
                try MySpotCheck.upsert { check }.execute(db)
            }
        } catch {
            Self.logger.error("A sent check wasn't remembered: \(String(describing: type(of: error)), privacy: .public)")
        }
        guard !fence.isEnded else {
            return result
        }
        statsStale = true
        afterCheck = Task { [weak self, refreshHistory, fence, previous = afterCheck] in
            await previous?.value
            if result.editID != nil, !fence.isEnded {
                await refreshHistory()
            }
            await self?.refresh()
        }
        return result
    }

    public func applyToCurate(cityID: String, cityName: String, note: String) async throws {
        guard let accountID, !fence.isEnded else {
            return
        }
        try await api.applyToCurate(cityID, note)
        let sent = CuratorApplicationSent(id: accountID, cityID: cityID, cityName: cityName, sentAt: now())
        do {
            try await database.write { [fence] db in
                guard !fence.isEnded else {
                    return
                }
                try CuratorApplicationSent.upsert { sent }.execute(db)
            }
        } catch {
            Self.logger.error("A sent application wasn't remembered: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Throws when it can't read, so a read error is never taken for a first look.
    public func celebrationMark() async throws -> CelebrationMark? {
        guard let accountID else {
            return nil
        }
        return try await database.read { db in try CelebrationMark.find(accountID).fetchOne(db) }
    }

    public func saveCelebrationMark(_ mark: CelebrationMark) async {
        guard !fence.isEnded else {
            return
        }
        do {
            try await database.write { [fence] db in
                guard !fence.isEnded else {
                    return
                }
                try CelebrationMark.upsert { mark }.execute(db)
            }
        } catch {
            Self.logger.error("The celebration mark wasn't saved: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Once the account curates, its application is answered.
    public func forgetCuratorApplication() async {
        guard let accountID, !fence.isEnded else {
            return
        }
        do {
            try await database.write { [fence] db in
                guard !fence.isEnded else {
                    return
                }
                try CuratorApplicationSent.find(accountID).delete().execute(db)
            }
        } catch {
            Self.logger.error("The application wasn't forgotten: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// For an ended account: what it still had on the way lands nowhere.
    public func reset() async {
        watchingHistory?.cancel()
        refreshing?.cancel()
        afterCheck?.cancel()
        do {
            try await database.write { [fence] db in
                fence.end()
                try ContributorStats.delete().execute(db)
                try CelebrationMark.delete().execute(db)
                try MySpotCheck.delete().execute(db)
                try CuratorApplicationSent.delete().execute(db)
            }
        } catch {
            fence.end()
            Self.logger.error("Contributor data wasn't cleared: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private func onSiteLocation(for prompt: SpotCheckPrompt) async -> SpotCheckLocation? {
        var fix: CLLocation? = prompt.fix
        if now().timeIntervalSince(prompt.fix.timestamp) > Self.fixLifetime {
            fix = try? await location.currentFix()
        }
        guard let fix, Self.isAtSpot(fix, latitude: prompt.latitude, longitude: prompt.longitude) else {
            return nil
        }
        return SpotCheckLocation(
            latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude,
            accuracy: fix.horizontalAccuracy,
        )
    }
}

// MARK: - AccountFence

/// Ends once, on `reset()`: every call checks it first and every write inside its transaction, so nothing lands for an
/// ended account, whether it began before the end or after.
private final class AccountFence: Sendable {

    // MARK: Computed Properties

    var isEnded: Bool {
        value.load(ordering: .relaxed)
    }

    // MARK: Properties

    private let value = Atomic(false)

    // MARK: Functions

    func end() {
        value.store(true, ordering: .relaxed)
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
