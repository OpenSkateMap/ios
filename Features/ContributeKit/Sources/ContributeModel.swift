import AccountKit
import ContributionsKit
import CoreLocation
import FactoryKit
import LocationKit
import MapKit
import Observation
import os
import ReviewKit
import SpotModelKit
import SQLiteData
import SQLiteKit

@MainActor
@Observable
final class ContributeModel {

    // MARK: Types

    struct Summary: Equatable {
        var added = 0
        var onTheMap = 0
        var waiting = 0
    }

    enum Discard: Equatable {
        case done
        case alreadySending
        case failed
    }

    /// The person is at this spot now, with the fix that says so, and hasn't checked it this week.
    struct AtSpot: Equatable {
        let spot: SpotIndex
        let prompt: SpotCheckPrompt
    }

    // MARK: Static Properties

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "contribute")
    private static let freshFixInterval = Duration.seconds(5 * 60)
    /// An application the admins haven't answered stops showing after a month: a declined one is never announced.
    private static let applicationShown: TimeInterval = 30 * 24 * 60 * 60

    // MARK: Computed Properties

    var summary: Summary {
        spots.reduce(into: Summary()) { summary, spot in
            switch spot.badge {
            case .approved where !spot.isEdit: summary.onTheMap += 1
            case .sending, .waitingForNetwork, .pending: summary.waiting += 1
            case .approved, .failed, .rejected, .private, .removed: break
            }
            // A spot an admin took down no longer counts, as on the profile.
            if !spot.isEdit, !spot.isRemoved {
                summary.added += 1
            }
        }
    }

    var reviewWaiting: Int? {
        guard reviewSession.isQueueKnown else {
            return nil
        }
        return reviewSession.cards.count + reviewSession.videoCards.count
    }

    var showsReviewQueue: Bool {
        isCurator || (reviewWaiting ?? 0) > 0
    }

    var isCurator: Bool {
        authSession.isCurator
    }

    var isAdmin: Bool {
        authSession.isAdmin
    }

    /// Everyone's median from sending to a decision, once the server has enough of them.
    var typicalReviewHours: Int? {
        contributor.stats?.typicalReviewHours
    }

    var statsSummary: StatsSummary? {
        StatsSummary(stats: contributor.stats, curatorProgress: authSession.account?.curatorProgress)
    }

    /// The first steps done so far, until Level 2 or all three; nothing before the stats load, so the card never
    /// flashes for someone past it.
    var starterSteps: Set<StarterView.Step>? {
        guard let stats = contributor.stats, stats.level < 2 else {
            return nil
        }
        var done = Set<StarterView.Step>()
        if spots.contains(where: { !$0.isEdit }) {
            done.insert(.addSpot)
        }
        if spots.contains(where: { $0.isEdit && $0.photoCount > 0 }) {
            done.insert(.addPhoto)
        }
        if (stats.checksSent ?? 0) > 0 || !contributor.checks.isEmpty {
            done.insert(.check)
        }
        return done.count == StarterView.Step.allCases.count ? nil : done
    }

    /// The last eight weeks from what this device's history sent (private spots never count) and checked.
    var weekDots: WeekDots? {
        guard let stats = contributor.stats else {
            return nil
        }
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let sent = spots.filter { spot in
            if spot.isUnsent {
                return false
            }
            if case .private = spot.badge {
                return false
            }
            return true
        }
        return WeekDots(
            stats: stats,
            activity: sent.map(\.date) + contributor.checks.map(\.checkedAt),
            now: Date(),
            calendar: calendar,
        )
    }

    var curatorCard: CuratorInviteView.Content? {
        guard let account = authSession.account, account.role == .user else {
            return nil
        }
        let sent = contributor.curatorApplication.flatMap { $0.sentAt.distance(to: Date()) < Self.applicationShown ? $0 : nil }
        if let invite = account.curatorInvite, sent?.cityID != invite.cityID {
            return .invite(invite)
        }
        return sent.map { .sent(cityName: $0.cityName) }
    }

    /// What a celebration compares with what's been announced; nil until the stats have loaded once.
    var celebrationInput: Celebration.Input? {
        guard let stats = contributor.stats, let account = authSession.account else {
            return nil
        }
        return Celebration.Input(
            stats: stats,
            approvals: approvedSpots.map {
                Celebration.Approval(id: $0.id, title: $0.title, isNewSpot: !$0.isEdit, photoCount: $0.photoCount)
            },
            role: account.role,
            invitedCityName: account.curatorInvite?.cityName,
        )
    }

    /// Approved, public and still on the map: what the level line counts.
    var onTheMap: (spots: Int, photos: Int) {
        let approved = approvedSpots
        return (approved.count { !$0.isEdit }, approved.reduce(0) { $0 + $1.photoCount })
    }

    private var approvedSpots: [YourSpot] {
        spots.filter { $0.badge == .approved && !$0.isUnsent }
    }

    // MARK: Properties

    private(set) var atSpot: AtSpot?

    @ObservationIgnored @Fetch(YourSpotsRequest()) var spots = []
    @ObservationIgnored @Fetch(NearYouRequest(origin: nil)) var nearYou = NearYou()

    @ObservationIgnored @Injected(\.contributionsSession) private var session
    @ObservationIgnored @Injected(\.authSession) private var authSession
    @ObservationIgnored @Injected(\.reviewSession) private var reviewSession
    @ObservationIgnored @Injected(\.locationManager) private var locationManager
    @ObservationIgnored @Injected(\.contributorSession) private var contributor
    @ObservationIgnored private var nearYouOrigin: NearYouRequest.Origin?
    @ObservationIgnored private var lastFreshFix: ContinuousClock.Instant?
    @ObservationIgnored private var findingSpot: Task<Void, Never>?
    @ObservationIgnored private var watchingRole: Task<Void, Never>?
    @ObservationIgnored private lazy var celebrations = CelebrationQueue(sources: CelebrationQueue.Sources(
        input: { [weak self] in self?.celebrationInput },
        mark: { [weak self] in try await self?.contributor.celebrationMark() },
        saveMark: { [weak self] mark in await self?.contributor.saveCelebrationMark(mark) },
        pullHistory: { [weak self] in await self?.pullHistory() ?? false },
        refreshStats: { [weak self] in await self?.contributor.refresh() },
    ))

    // MARK: Lifecycle

    isolated deinit {
        watchingRole?.cancel()
        findingSpot?.cancel()
    }

    // MARK: Static Functions

    /// Core Location answers these over IPC, which can hold the main thread up.
    @concurrent
    private nonisolated static func locationState(_ manager: LocationManager) async -> (Bool, CLLocationCoordinate2D?) {
        let isAuthorized = await manager.isAuthorized()
        return (isAuthorized, isAuthorized ? await manager.lastLocation() : nil)
    }

    /// A fresh fix reorders the cards someone may already be reading, so only a real move does.
    private static func movedEnough(from origin: NearYouRequest.Origin?, to fix: CLLocationCoordinate2D) -> Bool {
        guard let origin, origin.measuresDistance else {
            return true
        }
        let shown = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        return shown.distance(from: CLLocation(latitude: fix.latitude, longitude: fix.longitude)) > 500
    }

    // MARK: Functions

    /// A pull the person started; false when the submission history didn't come back (the queue reports its own).
    func refresh() async -> Bool {
        async let queue: Void = loadReviewQueue()
        async let stats = contributor.refresh()
        let refreshed = await session.pull()
        await queue
        _ = await stats
        return refreshed
    }

    /// Stats now and whenever the history changes; an application is answered once the account curates.
    func startStats() {
        contributor.start()
        guard watchingRole == nil else {
            return
        }
        watchingRole = Task { [weak self] in
            for await curates in Observations({ [weak self] in self?.authSession.account.map { $0.role != .user } ?? false }) {
                guard let self, !Task.isCancelled else {
                    return
                }
                if curates {
                    await contributor.forgetCuratorApplication()
                }
            }
        }
    }

    /// The spot the person is at right now, from a fresh fix, among the ones Near You found; only when location is
    /// already allowed.
    /// The next call, or an answer, replaces one still looking, so a card that was answered never comes back.
    func findSpotHere() async {
        findingSpot?.cancel()
        let spots = nearYou.spots.map(\.spot)
        let task = Task { [weak self, contributor] in
            let prompt = await contributor.checkPrompt(among: spots)
            guard let self, !Task.isCancelled else {
                return
            }
            atSpot = prompt.flatMap { prompt in
                spots.first { $0.id == prompt.spotID }.map { AtSpot(spot: $0, prompt: prompt) }
            }
        }
        findingSpot = task
        await task.value
    }

    func check(_ answer: SpotCheckAnswer, at here: AtSpot) async throws -> SpotCheckResult {
        findingSpot?.cancel()
        let result = try await contributor.check(here.prompt, answer: answer)
        // A look started while the answer was out would bring the answered card back.
        findingSpot?.cancel()
        atSpot = nil
        return result
    }

    func applyToCurate(_ city: CuratorCity, note: String) async throws {
        try await contributor.applyToCurate(cityID: city.cityID, cityName: city.cityName, note: note)
        await authSession.refreshAccount()
    }

    /// The celebration to show next, if any: one waiting, else what the latest stats and history bring.
    func nextCelebration() async -> (celebration: Celebration, bursts: Bool)? {
        await celebrations.next()
    }

    /// Called as the tab starts showing it.
    func celebrationDelivered(_ celebration: Celebration) {
        celebrations.delivered(celebration)
    }

    func confettiBurst() {
        celebrations.confettiBurst()
    }

    func startForegroundSession() {
        celebrations.startForegroundSession()
    }

    /// Around the person's last fix once allowed (never asked for here), else the map's last camera; then, when allowed,
    /// around a fresh fix at most every few minutes, since the last one may be from a flight ago.
    func loadNearYou() async {
        let (isAuthorized, lastFix) = await Self.locationState(locationManager)
        await showNearYou(
            around: lastFix.map { .rounded(latitude: $0.latitude, longitude: $0.longitude, measuresDistance: true) }
                ?? MKCoordinateRegion.storedLastMap.map {
                    .rounded(latitude: $0.center.latitude, longitude: $0.center.longitude, measuresDistance: false)
                }
        )
        guard isAuthorized, lastFreshFix.map({ $0.duration(to: .now) > Self.freshFixInterval }) ?? true else {
            return
        }
        lastFreshFix = .now
        guard let fix = try? await locationManager.currentLocation(), Self.movedEnough(from: nearYouOrigin, to: fix) else {
            return
        }
        await showNearYou(around: .rounded(latitude: fix.latitude, longitude: fix.longitude, measuresDistance: true))
    }

    func loadReviewQueue() async {
        await reviewSession.load()
    }

    func retry(_ id: String) async -> Bool {
        do {
            try await session.retry(id)
            return true
        } catch {
            Self.logger.error("Retry failed: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    func discard(_ id: String) async -> Discard {
        do {
            return try await session.discard(id) ? .done : .alreadySending
        } catch {
            Self.logger.error("Discard failed: \(String(describing: type(of: error)), privacy: .public)")
            return .failed
        }
    }

    /// The history pulled and read back, so what's compared next is what the server has.
    private func pullHistory() async -> Bool {
        guard await session.pull() else {
            return false
        }
        do {
            try await $spots.load(YourSpotsRequest())
            return true
        } catch {
            Self.logger.error("Your Spots couldn't load: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    private func showNearYou(around origin: NearYouRequest.Origin?) async {
        guard origin != nearYouOrigin else {
            return
        }
        nearYouOrigin = origin
        do {
            try await $nearYou.load(NearYouRequest(origin: origin), scheduler: .backgroundRead)
        } catch {
            Self.logger.error("Near You couldn't load: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

}
