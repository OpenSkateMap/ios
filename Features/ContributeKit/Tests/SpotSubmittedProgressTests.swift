import CustomDump
import SpotModelKit
import Testing
@testable import ContributeKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SpotSubmittedProgressTests {

    private static let stats = ContributorStats(id: "rider", points: 60, level: 2, levelPoints: 50, nextLevelPoints: 150)
    private static let strings = ContributeKitStrings.SpotSubmitted.Progress.self

    @Test
    func `a new spot without photos counts its 25`() {
        expectNoDifference(SpotSubmittedModel.progressLine(stats: Self.stats, photos: 0), Self.strings.toNext(65, 3))
    }

    @Test
    func `photos add 5 each up to three, and 10 for being the spot's first`() {
        expectNoDifference(SpotSubmittedModel.progressLine(stats: Self.stats, photos: 2), Self.strings.toNext(45, 3))
        expectNoDifference(SpotSubmittedModel.progressLine(stats: Self.stats, photos: 6), Self.strings.toNext(40, 3))
    }

    @Test
    func `reaching the next level says the level, and nothing shows before the stats load`() {
        var close = Self.stats
        close.points = 140

        expectNoDifference(SpotSubmittedModel.progressLine(stats: close, photos: 0), Self.strings.levelUp(3))
        #expect(SpotSubmittedModel.progressLine(stats: nil, photos: 3) == nil)
    }
}
