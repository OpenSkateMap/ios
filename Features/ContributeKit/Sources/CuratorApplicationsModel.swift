import FactoryKit
import Foundation
import Observation
import os
import ReviewKit

/// Admins' curator applications: loaded when the list opens, a decision taking its row away.
@MainActor
@Observable
final class CuratorApplicationsModel {

    // MARK: Types

    enum Phase: Equatable {
        case loading
        case loaded([CuratorApplication])
        case failed
    }

    // MARK: Static Properties

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "curators")

    // MARK: Properties

    private(set) var phase = Phase.loading
    private(set) var deciding = Set<CuratorApplication.ID>()

    @ObservationIgnored @Injected(\.curatorApplicationsAPIManager) private var api

    // MARK: Functions

    func load() async {
        do {
            phase = try await .loaded(api.list())
        } catch {
            Self.logger.notice("Curator applications didn't load: \(String(describing: type(of: error)), privacy: .public)")
            if case .loading = phase {
                phase = .failed
            }
        }
    }

    /// False when it didn't go through; the row stays.
    func decide(_ id: CuratorApplication.ID, approve: Bool) async -> Bool {
        guard !deciding.contains(id) else {
            return true
        }
        deciding.insert(id)
        defer { deciding.remove(id) }
        do {
            if approve {
                try await api.approve(id)
            } else {
                try await api.decline(id)
            }
            if case .loaded(let applications) = phase {
                phase = .loaded(applications.filter { $0.id != id })
            }
            return true
        } catch {
            Self.logger.notice("A curator decision failed: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }
}
