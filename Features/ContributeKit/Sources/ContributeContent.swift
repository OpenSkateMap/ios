import LibraryMatchKit
import SpotModelKit

// MARK: - ContributeContent

/// The Contribute tab as it shows, built in one pass from the models: its sections in order, what each row holds, and
/// the facts its headers and bar show. Cells read their row from here, and a row reconfigures only when it changed.
struct ContributeContent: Equatable {

    // MARK: Nested Types

    nonisolated enum Section: Hashable {
        case check
        case nearYou
        case photoMatches
        case photos
        case hero
        case starter
        case curator
        case ways
        case yourSpots
    }

    nonisolated enum Item: Hashable {
        case check
        case nearYou(SpotIndex.ID)
        case libraryMatch(LibraryMatch.ID)
        case photosNote
        case noNearYou
        case hero
        case starter
        case curatorInvite
        case reviewQueue
        case curatorApplications
        case noSpots
        case spot(YourSpot.ID)
    }

    /// What a row shows, one case per kind of cell content.
    enum Row: Equatable {
        case check(ContributeModel.AtSpot)
        case nearYou(NearYou.Spot)
        case libraryMatch(LibraryMatchCard)
        case photosNote
        case noNearYou
        case hero(ContributeHeroView.Content)
        case starter(done: Set<StarterView.Step>)
        case curatorInvite(CuratorInviteView.Content)
        case reviewQueue(title: String, subtitle: String)
        case curatorApplications
        case noSpots
        case spot(YourSpot)
    }

    struct Block: Equatable {
        let section: Section
        let items: [Item]
    }

    // MARK: Static Properties

    static let latestSpots = 3

    // MARK: Properties

    private(set) var sections = [Block]()
    private(set) var rows = [Item: Row]()
    /// Near You's header: the nearest spot's city.
    let cityName: String?
    /// Your Spots' See All.
    let hasMoreSpots: Bool
    /// Under the title: what yours add up to.
    let summaryText: String?
    /// Near You's cards, nearest first among those without a photo first.
    let nearYouSpots: [NearYou.Spot]
    let matchCards: [LibraryMatchCard]

    // MARK: Lifecycle

    init(spots: [YourSpot],
         nearYou: NearYou,
         atSpot: ContributeModel.AtSpot?,
         starterSteps: Set<StarterView.Step>?,
         curatorCard: CuratorInviteView.Content?,
         isCurator: Bool,
         isAdmin: Bool,
         showsReviewQueue: Bool,
         reviewWaiting: Int?,
         summary: ContributeModel.Summary,
         photos: FromYourPhotosModel.Content) {
        let latest = Array(spots.prefix(Self.latestSpots))
        cityName = nearYou.cityName
        hasMoreSpots = spots.count > latest.count
        summaryText = Self.summaryText(for: summary)
        nearYouSpots = nearYou.spots
        if case .matches(let cards, _) = photos {
            matchCards = cards
        } else {
            matchCards = []
        }
        if let atSpot {
            append(.check, [(.check, .check(atSpot))])
        }
        if nearYou.hasOrigin {
            append(
                .nearYou,
                nearYou.spots.isEmpty
                    ? [(.noNearYou, .noNearYou)]
                    : nearYou.spots.map { (.nearYou($0.id), .nearYou($0)) },
            )
        }
        append(.hero, [(.hero, .hero(Self.heroContent(for: summary)))])
        if let starterSteps {
            append(.starter, [(.starter, .starter(done: starterSteps))])
        }
        if case .matches(let cards, let isLimited) = photos {
            append(.photoMatches, cards.map { (.libraryMatch($0.id), .libraryMatch($0)) })
            if isLimited {
                append(.photos, [(.photosNote, .photosNote)])
            }
        }
        if let curatorCard {
            append(.curator, [(.curatorInvite, .curatorInvite(curatorCard))])
        }
        var ways = [(Item, Row)]()
        if showsReviewQueue {
            let title = isCurator
                ? ContributeKitStrings.Contribute.ReviewQueue.title
                : ContributeKitStrings.ReviewQueue.ownerTitle
            ways.append((.reviewQueue, .reviewQueue(title: title, subtitle: Self.reviewSubtitle(waiting: reviewWaiting))))
        }
        if isAdmin {
            ways.append((.curatorApplications, .curatorApplications))
        }
        if !ways.isEmpty {
            append(.ways, ways)
        }
        append(.yourSpots, latest.isEmpty ? [(.noSpots, .noSpots)] : latest.map { (.spot($0.id), .spot($0)) })
    }

    init(model: ContributeModel, photos: FromYourPhotosModel) {
        self.init(
            spots: model.spots,
            nearYou: model.nearYou,
            atSpot: model.atSpot,
            starterSteps: model.starterSteps,
            curatorCard: model.curatorCard,
            isCurator: model.isCurator,
            isAdmin: model.isAdmin,
            showsReviewQueue: model.showsReviewQueue,
            reviewWaiting: model.reviewWaiting,
            summary: model.summary,
            photos: photos.content,
        )
    }

    // MARK: Static Functions

    static func heroContent(for summary: ContributeModel.Summary) -> ContributeHeroView.Content {
        guard summary.added > 0 else {
            return ContributeHeroView.Content(
                headline: ContributeKitStrings.Contribute.Hero.Empty.headline,
                message: ContributeKitStrings.Contribute.Hero.Empty.message,
            )
        }
        return ContributeHeroView.Content(
            headline: ContributeKitStrings.Contribute.Hero.Summary.headline,
            message: ContributeKitStrings.Contribute.Hero.Summary.message,
        )
    }

    /// What yours add up to, under the title; nothing before the first spot.
    static func summaryText(for summary: ContributeModel.Summary) -> String? {
        guard summary.added > 0 else {
            return nil
        }
        var parts = [ContributeKitStrings.Contribute.Hero.Summary.added(summary.added)]
        if summary.onTheMap > 0 {
            parts.append(ContributeKitStrings.Contribute.Hero.Summary.onTheMap(summary.onTheMap))
        }
        if summary.waiting > 0 {
            parts.append(ContributeKitStrings.Contribute.Hero.Summary.waiting(summary.waiting))
        }
        return parts.joined(separator: " · ")
    }

    static func reviewSubtitle(waiting: Int?) -> String {
        switch waiting {
        case nil: ContributeKitStrings.Contribute.ReviewQueue.subtitle
        case 0: ContributeKitStrings.Contribute.ReviewQueue.nothingWaiting
        case let count?: ContributeKitStrings.Contribute.ReviewQueue.waiting(count)
        }
    }

    // MARK: Functions

    /// Rows on screen in both whose content differs: the ones to reconfigure.
    func changedItems(since old: ContributeContent, shown: Set<Item>) -> [Item] {
        rows.compactMap { item, row in
            shown.contains(item) && old.rows[item].map { $0 != row } == true ? item : nil
        }
    }

    /// Whether a header's text or accessory moved: Near You's city or its rail-or-list layout, or Your Spots' See All.
    func headersChanged(since old: ContributeContent) -> Bool {
        cityName != old.cityName || nearYouSpots.isEmpty != old.nearYouSpots.isEmpty || hasMoreSpots != old.hasMoreSpots
    }

    private mutating func append(_ section: Section, _ items: [(Item, Row)]) {
        sections.append(Block(section: section, items: items.map(\.0)))
        for (item, row) in items {
            rows[item] = row
        }
    }
}
