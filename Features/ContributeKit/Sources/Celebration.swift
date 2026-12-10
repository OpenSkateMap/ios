import AccountKit
import Foundation
import SpotModelKit

// MARK: - Celebration

/// What a new stats or history answer brings to announce, against what was already announced (`CelebrationMark`).
/// Everything that lands together is one moment: the headline goes by priority, the rest are lines under it.
nonisolated struct Celebration: Equatable {

    // MARK: Nested Types

    enum Moment: Equatable {
        case curator(city: String?)
        case level(Int)
        case streak(weeks: Int)
        case firstApproval(title: String)
        case newSpot(title: String)

        /// Eight weeks is announced quietly; every other moment earns the confetti.
        var isConfetti: Bool {
            self != .streak(weeks: 8)
        }
    }

    struct Approval: Equatable {
        let id: String
        let title: String
        let isNewSpot: Bool
        let photoCount: Int
    }

    struct Input: Equatable {
        let stats: ContributorStats
        /// Approved, public and still on the map, newest first.
        let approvals: [Approval]
        let role: Account.Role
        let invitedCityName: String?
    }

    // MARK: Static Properties

    private static let streakMilestones = [4, 8, 12, 26]
    private static let weeksInYear = 52

    // MARK: Properties

    /// The headline first.
    let moments: [Moment]
    /// Approvals no moment names, said quietly and grouped.
    let quietApprovals: [Approval]
    /// Gained since the last announcement.
    let points: Int

    // MARK: Static Functions

    /// The celebration, if anything's new, and the mark to store; without a mark the account's present is the baseline.
    static func evaluate(_ input: Input, since mark: CelebrationMark?) -> (Celebration?, CelebrationMark) {
        let stats = input.stats
        let baseline = CelebrationMark(
            id: stats.id,
            approvedIDs: input.approvals.map(\.id),
            level: stats.level,
            streakWeeks: stats.streakWeeks,
            points: stats.points,
            role: CelebrationMark.Role(input.role),
            invitedCityName: input.invitedCityName,
        )
        guard let mark else {
            return (nil, baseline)
        }
        let announced = Set(mark.approvedIDs)
        let new = input.approvals.filter { !announced.contains($0.id) }
        var moments = [Moment]()
        if mark.role == .user, input.role != .user {
            moments.append(.curator(city: mark.invitedCityName ?? input.invitedCityName))
        }
        if stats.level > mark.level {
            moments.append(.level(stats.level))
        }
        if let weeks = milestone(from: mark.streakWeeks, to: stats.streakWeeks) {
            moments.append(.streak(weeks: weeks))
        }
        let named = new.first { $0.isNewSpot } ?? (announced.isEmpty ? new.first : nil)
        if let named {
            moments.append(announced.isEmpty ? .firstApproval(title: named.title) : .newSpot(title: named.title))
        }
        var next = baseline
        next.approvedIDs = mark.approvedIDs + new.map(\.id)
        next.level = max(mark.level, stats.level)
        next.invitedCityName = input.invitedCityName ?? (baseline.role == mark.role ? mark.invitedCityName : nil)
        let quiet = new.filter { $0.id != named?.id }
        guard !moments.isEmpty || !quiet.isEmpty else {
            // INVARIANT: Points gained with nothing to announce wait for the next notice, which says them all.
            next.points = mark.points
            return (nil, next)
        }
        return (Celebration(moments: moments, quietApprovals: quiet, points: max(stats.points - mark.points, 0)), next)
    }

    /// The biggest milestone a run passed on its way from `old` to `new` weeks: 4, 8, 12, 26, then every year.
    static func milestone(from old: Int, to new: Int) -> Int? {
        guard new > old else {
            return nil
        }
        let years = stride(from: weeksInYear, through: new, by: weeksInYear)
        return (streakMilestones + years).last { $0 > old && $0 <= new }
    }
}

extension CelebrationMark.Role {
    nonisolated init(_ role: Account.Role) {
        switch role {
        case .user: self = .user
        case .editor: self = .editor
        case .admin: self = .admin
        }
    }
}
