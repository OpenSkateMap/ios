import CustomDump
import Foundation
import SpotModelKit
import Testing
@testable import ContributeKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct YourSpotGroupTests {

    private static func spot(_ id: String, _ badge: YourSpot.Badge, unsent: Bool = false) -> YourSpot {
        YourSpot(
            id: id,
            title: id,
            isEdit: false,
            kind: .street,
            cityName: nil,
            coverKey: nil,
            thumbhash: nil,
            badge: badge,
            spotID: nil,
            date: Date(timeIntervalSince1970: 0),
            isUnsent: unsent,
        )
    }

    @Test
    func `what's on its way leads In Review, then what's on the map, then what needs another look`() {
        let wayBack = YourSpot.WayBack(line: "Got another angle?", action: .newSpot)
        let spots = [
            Self.spot("failed", .failed(reason: "Too big"), unsent: true),
            Self.spot("sending", .sending, unsent: true),
            Self.spot("rejected", .rejected(reason: "Not a spot", wayBack: wayBack)),
            Self.spot("approved", .approved),
            Self.spot("pending", .pending),
            Self.spot("private", .private(collection: "Weekend Lines")),
            Self.spot("removed", .removed(reason: "Gone")),
        ]

        let groups = YourSpotGroup.grouping(spots).map { ($0.group, $0.spots.map(\.id)) }

        expectNoDifference(groups.map(\.0), [.inReview, .onTheMap, .needsAnotherLook])
        expectNoDifference(groups.map(\.1), [["failed", "sending", "pending"], ["approved", "private"], ["rejected", "removed"]])
    }

    @Test
    func `the first group with spots shows until one is picked, and a picked group with nothing in it shows empty`() {
        let spots = [Self.spot("approved", .approved), Self.spot("removed", .removed(reason: "Gone"))]

        let unpicked = YourSpotGroup.shown(picked: nil, in: spots)
        let picked = YourSpotGroup.shown(picked: .needsAnotherLook, in: spots)
        let empty = YourSpotGroup.shown(picked: .inReview, in: spots)

        #expect(unpicked.group == .onTheMap)
        expectNoDifference(unpicked.spots.map(\.id), ["approved"])
        #expect(picked.group == .needsAnotherLook)
        expectNoDifference(picked.spots.map(\.id), ["removed"])
        #expect(empty.group == .inReview)
        #expect(empty.spots.isEmpty)
    }

    @Test
    func `a row keeps its badge only where the group doesn't say it`() {
        let wayBack = YourSpot.WayBack(line: "", action: nil)
        let hidden: [YourSpot.Badge] = [.pending, .approved, .rejected(reason: nil, wayBack: wayBack)]
        let shown: [YourSpot.Badge] = [
            .sending,
            .waitingForNetwork,
            .failed(reason: "x"),
            .private(collection: nil),
            .removed(reason: "x"),
        ]

        #expect(hidden.allSatisfy { !YourSpotGroup.showsBadge($0) })
        #expect(shown.allSatisfy(YourSpotGroup.showsBadge))
    }

    @Test
    func `the typical wait reads in hours under a day and in days from there, and nothing without it`() {
        let strings = ContributeKitStrings.Contribute.YourSpots.TypicalWait.self

        expectNoDifference(
            [nil, 0, 5, 19, 20, 35, 36, 80].map(YourSpotGroup.typicalWait(hours:)),
            [
                nil,
                strings.hours(1),
                strings.hours(5),
                strings.hours(19),
                strings.days(1),
                strings.days(1),
                strings.days(2),
                strings.days(3),
            ],
        )
    }
}
