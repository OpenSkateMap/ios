import Foundation

// MARK: - YourSpotGroup

/// Your Spots in full, by where each one stands. What's still on its way (sending, waiting for network, failed) leads
/// In Review, as it led the list; a private spot sits with what's on the map, a removed one with what needs another
/// look.
nonisolated enum YourSpotGroup: Hashable, CaseIterable {
    case inReview
    case onTheMap
    case needsAnotherLook

    // MARK: Computed Properties

    var title: String {
        switch self {
        case .inReview: ContributeKitStrings.Contribute.YourSpots.Group.inReview
        case .onTheMap: ContributeKitStrings.Contribute.YourSpots.Group.onTheMap
        case .needsAnotherLook: ContributeKitStrings.Contribute.YourSpots.Group.needsAnotherLook
        }
    }

    // MARK: Lifecycle

    init(_ badge: YourSpot.Badge) {
        self =
            switch badge {
            case .sending, .waitingForNetwork, .failed, .pending: .inReview
            case .approved, .private: .onTheMap
            case .rejected, .removed: .needsAnotherLook
            }
    }

    // MARK: Static Functions

    /// The groups that have spots, in order, each keeping the history's order.
    static func grouping(_ spots: [YourSpot]) -> [(group: Self, spots: [YourSpot])] {
        let byGroup = Dictionary(grouping: spots) { Self($0.badge) }
        return allCases.compactMap { group in byGroup[group].map { (group, $0) } }
    }

    /// In Review's footer: how long curators usually take, when the server knows.
    static func typicalWait(hours: Int?) -> String? {
        guard let hours else {
            return nil
        }
        let strings = ContributeKitStrings.Contribute.YourSpots.TypicalWait.self
        return hours < 20 ? strings.hours(max(hours, 1)) : strings.days(max((hours + 12) / 24, 1))
    }

    /// A row's badge stays only for what its group doesn't already say.
    static func showsBadge(_ badge: YourSpot.Badge) -> Bool {
        switch badge {
        case .pending, .approved, .rejected: false
        case .sending, .waitingForNetwork, .failed, .private, .removed: true
        }
    }
}
