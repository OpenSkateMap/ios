public import APIClientKit
public import Foundation
public import OpenAPIRuntime

// MARK: - CuratorApplication

/// Someone asking to curate a city, as admins see it.
public struct CuratorApplication: Identifiable, Equatable, Sendable {
    public let id: String
    public let applicantName: String
    public let applicantUsername: String?
    public let cityName: String
    public let spotsOnMap: Int
    /// Their contributions curators or admins turned down in the last 90 days.
    public let rejectsLast90Days: Int
    public let note: String
    public let createdAt: Date

    public init(id: String,
                applicantName: String,
                applicantUsername: String?,
                cityName: String,
                spotsOnMap: Int,
                rejectsLast90Days: Int,
                note: String,
                createdAt: Date) {
        self.id = id
        self.applicantName = applicantName
        self.applicantUsername = applicantUsername
        self.cityName = cityName
        self.spotsOnMap = spotsOnMap
        self.rejectsLast90Days = rejectsLast90Days
        self.note = note
        self.createdAt = createdAt
    }
}

// MARK: - CuratorApplicationsAPIManager

/// Admins' list of curator applications: approving makes the applicant the city's curator; declining is unannounced.
public struct CuratorApplicationsAPIManager: Sendable {
    public var list: @Sendable () async throws -> [CuratorApplication]
    public var approve: @Sendable (_ id: String) async throws -> Void
    public var decline: @Sendable (_ id: String) async throws -> Void

    public init(list: @escaping @Sendable () async throws -> [CuratorApplication],
                approve: @escaping @Sendable (_ id: String) async throws -> Void,
                decline: @escaping @Sendable (_ id: String) async throws -> Void) {
        self.list = list
        self.approve = approve
        self.decline = decline
    }
}

extension CuratorApplicationsAPIManager {
    public static func live(credentials: SessionCredentials,
                            makeClient: @escaping @Sendable ([any ClientMiddleware]) -> Client) -> CuratorApplicationsAPIManager {
        CuratorApplicationsAPIManager(
            list: {
                try await credentials.authorized(
                    makeClient,
                    signedOut: ReviewAPIError.unauthorized,
                    offline: ReviewAPIError.offline,
                    failure: ReviewAPIError.init,
                ) { try await $0.getCuratorApplications().ok.body.json.data }
                    .applications.map {
                        CuratorApplication(
                            id: $0.id,
                            applicantName: $0.applicant.name,
                            applicantUsername: $0.applicant.username,
                            cityName: $0.city.name,
                            spotsOnMap: $0.spotsOnMap,
                            rejectsLast90Days: $0.rejectsLast90Days,
                            note: $0.note,
                            createdAt: $0.createdAt,
                        )
                    }
            },
            approve: { id in
                _ = try await credentials.authorized(
                    makeClient,
                    signedOut: ReviewAPIError.unauthorized,
                    offline: ReviewAPIError.offline,
                    failure: ReviewAPIError.init,
                ) { try await $0.approveCuratorApplication(path: .init(applicationId: id)).ok }
            },
            decline: { id in
                _ = try await credentials.authorized(
                    makeClient,
                    signedOut: ReviewAPIError.unauthorized,
                    offline: ReviewAPIError.offline,
                    failure: ReviewAPIError.init,
                ) { try await $0.declineCuratorApplication(path: .init(applicationId: id)).ok }
            },
        )
    }

    public static let preview = CuratorApplicationsAPIManager(list: { [] }, approve: { _ in }, decline: { _ in })
}
