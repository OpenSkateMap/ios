import Foundation

extension Celebration {
    /// What the notice says: the headline, then its line, the other moments, the approvals grouped by spot, and the
    /// points they brought.
    func notice(spotsOnMap: Int, photosOnMap: Int) -> (title: String, line: String?) {
        let headline = moments.first
        var lines = [headline?.message(spotsOnMap: spotsOnMap, photosOnMap: photosOnMap)].compactMap(\.self)
        lines += moments.dropFirst().map(\.title)
        if let quiet = Self.quietLine(quietApprovals) {
            lines.append(quiet)
        }
        if points > 0 {
            let points = ContributeKitStrings.Celebration.points(points)
            lines = lines.isEmpty ? [points] : lines.dropLast() + [lines[lines.count - 1] + " " + points]
        }
        return (
            headline?.title ?? ContributeKitStrings.Celebration.Approved.title,
            lines.isEmpty
                ? nil
                : lines.joined(separator: "\n"),
        )
    }

    /// "2 photos of Bercy and 1 fix at République": photos and fixes counted per spot, new spots by name.
    private static func quietLine(_ approvals: [Approval]) -> String? {
        var photos = [String: Int]()
        var fixes = [String: Int]()
        var spots = [String]()
        var order = [String]()
        for approval in approvals {
            if !order.contains(approval.title) {
                order.append(approval.title)
            }
            if approval.isNewSpot {
                spots.append(approval.title)
            } else if approval.photoCount > 0 {
                photos[approval.title, default: 0] += approval.photoCount
            } else {
                fixes[approval.title, default: 0] += 1
            }
        }
        let items = order.flatMap { title -> [String] in
            var parts = [String]()
            if spots.contains(title) {
                parts.append(title)
            }
            if let count = photos[title] {
                parts.append(ContributeKitStrings.Celebration.Item.photos(
                    ContributeKitStrings.Celebration.Count.photos(count),
                    title,
                ))
            }
            if let count = fixes[title] {
                parts.append(ContributeKitStrings.Celebration.Item.fixes(
                    ContributeKitStrings.Celebration.Count.fixes(count),
                    title,
                ))
            }
            return parts
        }
        return items.isEmpty ? nil : ListFormatter.localizedString(byJoining: items)
    }
}

extension Celebration.Moment {
    var title: String {
        switch self {
        case .curator(let city?): ContributeKitStrings.Celebration.Curator.title(city)
        case .curator(nil): ContributeKitStrings.Celebration.Curator.titleNoCity
        case .level(let level): ContributeKitStrings.Celebration.Level.title(level)
        case .streak(4): ContributeKitStrings.Celebration.Streak.four
        case .streak(8): ContributeKitStrings.Celebration.Streak.eight
        case .streak(12): ContributeKitStrings.Celebration.Streak.twelve
        case .streak(26): ContributeKitStrings.Celebration.Streak.halfYear
        case .streak(52): ContributeKitStrings.Celebration.Streak.year
        case .streak(let weeks): ContributeKitStrings.Celebration.Streak.years(weeks / 52)
        case .firstApproval: ContributeKitStrings.Celebration.FirstApproval.title
        case .newSpot(let title): ContributeKitStrings.Celebration.NewSpot.title(title)
        }
    }

    func message(spotsOnMap: Int, photosOnMap: Int) -> String? {
        switch self {
        case .curator(let city?): ContributeKitStrings.Celebration.Curator.message(city)

        case .curator(nil): ContributeKitStrings.Celebration.Curator.messageNoCity

        case .level:
            switch (spotsOnMap, photosOnMap) {
            case (0, 0): nil

            case (_, 0): ContributeKitStrings.Celebration.Level
                .messageOneKind(ContributeKitStrings.Celebration.Count.spots(spotsOnMap))

            case (0, _): ContributeKitStrings.Celebration.Level
                .messageOneKind(ContributeKitStrings.Celebration.Count.photos(photosOnMap))

            default:
                ContributeKitStrings.Celebration.Level.message(
                    ContributeKitStrings.Celebration.Count.spots(spotsOnMap),
                    ContributeKitStrings.Celebration.Count.photos(photosOnMap),
                )
            }

        case .streak(4): ContributeKitStrings.Celebration.Streak.fourMessage

        case .streak(12): ContributeKitStrings.Celebration.Streak.twelveMessage

        case .streak(52): ContributeKitStrings.Celebration.Streak.yearMessage

        case .streak: nil

        case .firstApproval(let title): ContributeKitStrings.Celebration.FirstApproval.message(title)

        case .newSpot: nil
        }
    }
}
