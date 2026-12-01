import AccountKit
import CustomDump
import SpotModelKit
import Testing
@testable import ContributeKit

// MARK: - CelebrationQueueTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CelebrationQueueTests {

    // MARK: Nested Types

    private final class Store {
        var input: Celebration.Input?
        var mark: CelebrationMark?
        var marksSaved = [CelebrationMark]()
        var historyPulls = 0
        var historyComesBack = true
        var markFails = false
    }

    private struct MarkUnreadable: Error { }

    // MARK: Static Functions

    private static func input(points: Int, approvals: [Celebration.Approval] = []) -> Celebration.Input {
        Celebration.Input(
            stats: ContributorStats(id: "rider", points: points, level: 1, streakWeeks: 1, totalWeeks: 1),
            approvals: approvals,
            role: .user,
            invitedCityName: nil,
        )
    }

    private static func queue(_ store: Store) -> CelebrationQueue {
        CelebrationQueue(sources: CelebrationQueue.Sources(
            input: { store.input },
            mark: {
                if store.markFails {
                    throw MarkUnreadable()
                }
                return store.mark
            },
            saveMark: { store.mark = $0
                store.marksSaved.append($0)
            },
            pullHistory: {
                store.historyPulls += 1
                return store.historyComesBack
            },
            refreshStats: { },
        ))
    }

    // MARK: Functions

    @Test
    func `with no mark and a history that didn't come back, nothing is announced and no baseline is taken`() async {
        let store = Store()
        store.input = Self.input(
            points: 40,
            approvals: [Celebration.Approval(id: "a", title: "Bercy", isNewSpot: true, photoCount: 1)],
        )
        store.historyComesBack = false

        let found = await Self.queue(store).next()

        #expect(found == nil)
        #expect(store.historyPulls == 1)
        #expect(store.marksSaved.isEmpty)
    }

    @Test
    func `a mark that doesn't read announces nothing and saves nothing`() async {
        let store = Store()
        store.input = Self.input(points: 40)
        store.markFails = true

        let found = await Self.queue(store).next()

        #expect(found == nil)
        #expect(store.marksSaved.isEmpty)
    }

    @Test
    func `a celebration found while the tab is away waits until it's shown`() async throws {
        let store = Store()
        store.mark = CelebrationMark(id: "rider", approvedIDs: [], level: 1, streakWeeks: 1, points: 0)
        store.input = Self.input(
            points: 25,
            approvals: [Celebration.Approval(id: "a", title: "Bercy", isNewSpot: true, photoCount: 1)],
        )
        let queue = Self.queue(store)

        let found = await queue.next()
        let stillWaiting = await queue.next()
        queue.delivered(try #require(found).celebration)
        let afterShown = await queue.next()

        expectNoDifference(found?.celebration.moments, [.firstApproval(title: "Bercy")])
        expectNoDifference(stillWaiting?.celebration, found?.celebration)
        #expect(afterShown == nil)
        #expect(store.marksSaved.count == 1)
    }

    @Test
    func `the confetti bursts once a foreground session`() async {
        let store = Store()
        store.mark = CelebrationMark(id: "rider", approvedIDs: [], level: 1, streakWeeks: 1, points: 0)
        store.input = Self.input(
            points: 25,
            approvals: [Celebration.Approval(id: "a", title: "Bercy", isNewSpot: true, photoCount: 1)],
        )
        let queue = Self.queue(store)

        let first = await queue.next()
        queue.confettiBurst()
        let again = await queue.next()

        #expect(first?.bursts == true)
        #expect(again?.bursts == false)
    }
}
