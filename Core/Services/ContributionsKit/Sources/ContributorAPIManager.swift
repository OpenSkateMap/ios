public import APIClientKit
import Foundation
public import OpenAPIRuntime
public import SpotModelKit

// MARK: - SpotCheckLocation

public struct SpotCheckLocation: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Metres, as the phone reports it.
    public var accuracy: Double

    public init(latitude: Double, longitude: Double, accuracy: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
    }
}

// MARK: - ContributorAPIManager

/// Points and weeks, spot checks and curator applications: what the account does beyond sending.
public struct ContributorAPIManager: Sendable {
    public var stats: @Sendable (_ accountID: String, _ timeZone: String) async throws -> ContributorStats
    public var check: @Sendable (_ spotID: String, _ answer: SpotCheckAnswer, _ location: SpotCheckLocation?) async throws
        -> SpotCheckResult
    public var applyToCurate: @Sendable (_ cityID: String, _ note: String) async throws -> Void

    public init(stats: @escaping @Sendable (_ accountID: String, _ timeZone: String) async throws -> ContributorStats,
                check: @escaping @Sendable (_ spotID: String,
                                            _ answer: SpotCheckAnswer,
                                            _ location: SpotCheckLocation?) async throws -> SpotCheckResult,
                applyToCurate: @escaping @Sendable (_ cityID: String, _ note: String) async throws -> Void) {
        self.stats = stats
        self.check = check
        self.applyToCurate = applyToCurate
    }
}

extension ContributorAPIManager {
    public static func live(credentials: SessionCredentials,
                            makeClient: @escaping @Sendable ([any ClientMiddleware]) -> Client) -> ContributorAPIManager {
        ContributorAPIManager(
            stats: { accountID, timeZone in
                let stats = try await authorized(credentials, makeClient) {
                    try await $0.getMyStats(query: .init(timeZone: timeZone)).ok.body.json.data
                }
                return ContributorStats(accountID: accountID, stats)
            },
            check: { spotID, answer, location in
                let check = try await authorized(credentials, makeClient) {
                    try await $0.saveSpotCheck(
                        path: .init(spotId: spotID),
                        body: .json(.init(
                            answer: Components.Schemas.SpotCheckAnswer(answer),
                            latitude: location?.latitude,
                            longitude: location?.longitude,
                            accuracy: location?.accuracy,
                        )),
                    ).ok.body.json.data
                }
                return SpotCheckResult(
                    atSpot: check.atSpot,
                    counted: check.counted,
                    editID: check.editId,
                    editStatus: check.editStatus.flatMap(SubmissionStatus.init),
                )
            },
            applyToCurate: { cityID, note in
                _ = try await authorized(credentials, makeClient) {
                    try await $0.applyToCurate(body: .json(.init(cityId: cityID, note: note))).ok
                }
            },
        )
    }

    public static let preview = ContributorAPIManager(
        stats: { accountID, _ in
            ContributorStats(
                id: accountID,
                points: 110,
                level: 2,
                levelPoints: 50,
                nextLevelPoints: 150,
                streakWeeks: 3,
                bestStreakWeeks: 3,
                totalWeeks: 3,
                thisWeekCounted: true,
            )
        },
        check: { _, _, _ in SpotCheckResult(atSpot: true, counted: true) },
        applyToCurate: { _, _ in },
    )
}

// MARK: - Mapping

extension ContributorStats {
    init(accountID: String, _ stats: Components.Schemas.ContributorStats) {
        self.init(
            id: accountID,
            points: stats.points,
            level: stats.level,
            levelPoints: stats.levelPoints,
            nextLevelPoints: stats.nextLevelPoints,
            streakWeeks: stats.streakWeeks,
            bestStreakWeeks: stats.bestStreakWeeks,
            totalWeeks: stats.totalWeeks,
            thisWeekCounted: stats.thisWeekCounted,
            restWeeks: stats.restWeeks,
            typicalReviewHours: stats.typicalReviewHours.map { Int($0.rounded()) },
            checksSent: stats.checksSent,
            weeks: (stats.weeks ?? []).map { ContributorWeek(start: $0.start, state: .init($0.state)) },
        )
    }
}

extension ContributorWeek.State {
    init(_ state: Components.Schemas.StatsWeekState) {
        self =
            switch state {
            case .counted: .counted
            case .rest: .rest
            case .missed: .missed
            case .open: .open
            }
    }
}

extension SubmissionStatus {
    init?(_ status: Components.Schemas.SpotCheck.EditStatusPayload) {
        switch status {
        case .pending: self = .pending
        case .approved: self = .approved
        case .rejected: self = .rejected
        case ._empty_: return nil
        }
    }
}
