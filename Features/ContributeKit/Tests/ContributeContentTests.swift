import CustomDump
import SpotModelKit
import Testing
@testable import ContributeKit

// MARK: - ContributeContentTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ContributeContentTests {

    // MARK: Static Functions

    private static func content(summary: ContributeModel.Summary = ContributeModel.Summary(),
                                isCurator: Bool = false,
                                showsReviewQueue: Bool = false,
                                reviewWaiting: Int? = nil) -> ContributeContent {
        ContributeContent(
            spots: [],
            nearYou: NearYou(),
            atSpot: nil,
            starterSteps: nil,
            curatorCard: nil,
            isCurator: isCurator,
            isAdmin: false,
            showsReviewQueue: showsReviewQueue,
            reviewWaiting: reviewWaiting,
            summary: summary,
            photos: .hidden,
        )
    }

    // MARK: Functions

    @Test
    func `the summary under the title says only the counts there are, and nothing before the first spot`() {
        #expect(ContributeContent.summaryText(for: ContributeModel.Summary()) == nil)
        expectNoDifference(
            ContributeContent.summaryText(for: ContributeModel.Summary(added: 3, onTheMap: 0, waiting: 1)),
            [
                ContributeKitStrings.Contribute.Hero.Summary.added(3),
                ContributeKitStrings.Contribute.Hero.Summary.waiting(1),
            ].joined(separator: " · "),
        )
    }

    @Test
    func `the hero invites a first spot until there is one`() {
        expectNoDifference(
            ContributeContent.heroContent(for: ContributeModel.Summary()).headline,
            ContributeKitStrings.Contribute.Hero.Empty.headline,
        )
        expectNoDifference(
            ContributeContent.heroContent(for: ContributeModel.Summary(added: 1)).headline,
            ContributeKitStrings.Contribute.Hero.Summary.headline,
        )
    }

    @Test
    func `the review row says what's waiting once the queue is known`() {
        expectNoDifference(ContributeContent.reviewSubtitle(waiting: nil), ContributeKitStrings.Contribute.ReviewQueue.subtitle)
        expectNoDifference(
            ContributeContent.reviewSubtitle(waiting: 0),
            ContributeKitStrings.Contribute.ReviewQueue.nothingWaiting,
        )
        expectNoDifference(ContributeContent.reviewSubtitle(waiting: 4), ContributeKitStrings.Contribute.ReviewQueue.waiting(4))
    }

    @Test
    func `only a row whose content changed reconfigures, and only while it's shown`() {
        let before = Self.content(showsReviewQueue: true, reviewWaiting: nil)
        let after = Self.content(summary: ContributeModel.Summary(added: 1), showsReviewQueue: true, reviewWaiting: 2)

        let changed = Set(after.changedItems(since: before, shown: [.hero, .reviewQueue, .noSpots]))
        let hidden = after.changedItems(since: before, shown: [.noSpots])

        expectNoDifference(changed, [.hero, .reviewQueue])
        #expect(hidden.isEmpty)
    }

    @Test
    func `sections follow the tab's order, with Your Spots' empty row last`() {
        let content = Self.content(showsReviewQueue: true)

        expectNoDifference(content.sections.map(\.section), [.hero, .ways, .yourSpots])
        expectNoDifference(content.sections.last?.items, [.noSpots])
    }
}
