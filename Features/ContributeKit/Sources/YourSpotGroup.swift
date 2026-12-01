import Foundation

// MARK: - YourSpotGroup

/// Your Spots in full, by where each one stands, one group on screen at a time. What's still on its way (sending,
/// waiting for network, failed) leads In Review, as it led the list; a private spot sits with what's on the map, a
/// removed one with what needs another look.
nonisolated enum YourSpotGroup: Hashable, CaseIterable {
    case inReview
    case onTheMap
    case sentBack

    // MARK: Computed Properties

    var title: String {
        switch self {
        case .inReview: ContributeKitStrings.Contribute.YourSpots.Group.inReview
        case .onTheMap: ContributeKitStrings.Contribute.YourSpots.Group.onTheMap
        case .sentBack: ContributeKitStrings.Contribute.YourSpots.Group.sentBack
        }
    }

    /// What the group says while nothing is in it.
    var emptyState: (symbol: String, title: String, message: String) {
        let strings = ContributeKitStrings.Contribute.YourSpots.Nothing.self
        return switch self {
        case .inReview: ("clock", strings.InReview.title, strings.InReview.message)
        case .onTheMap: ("map", strings.OnTheMap.title, strings.OnTheMap.message)
        case .sentBack: ("arrow.uturn.backward", strings.SentBack.title, strings.SentBack.message)
        }
    }

    // MARK: Lifecycle

    init(_ badge: YourSpot.Badge) {
        self =
            switch badge {
            case .sending, .waitingForNetwork, .failed, .pending: .inReview
            case .approved, .private: .onTheMap
            case .rejected, .removed: .sentBack
            }
    }

    // MARK: Static Functions

    /// The groups that have spots, in order, each keeping the history's order.
    static func grouping(_ spots: [YourSpot]) -> [(group: Self, spots: [YourSpot])] {
        let byGroup = Dictionary(grouping: spots) { Self($0.badge) }
        return allCases.compactMap { group in byGroup[group].map { (group, $0) } }
    }

    /// The group on screen and its spots: the one the person picked, else the first that has any.
    static func shown(picked: Self?, in spots: [YourSpot]) -> (group: Self, spots: [YourSpot]) {
        let groups = grouping(spots)
        let group = picked ?? groups.first?.group ?? .inReview
        return (group, groups.first { $0.group == group }?.spots ?? [])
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
