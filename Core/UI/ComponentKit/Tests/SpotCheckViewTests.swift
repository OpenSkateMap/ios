import CustomDump
import Foundation
import SpotModelKit
import Testing
@testable import ComponentKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SpotCheckViewTests {
    init() throws {
        try #require(Bundle.module.preferredLocalizations.first == "en", "These read ComponentKit's English strings")
    }

    @Test
    func `a knobbed or gone answer says what the server did with it; a confirmation needs no line`() {
        let line = { (answer: SpotCheckAnswer, status: SubmissionStatus?) in
            SpotCheckView.confirmation(
                for: answer,
                result: SpotCheckResult(atSpot: true, counted: true, editID: status == nil ? nil : "e", editStatus: status),
            )
        }

        expectNoDifference(
            [line(.knobbed, .approved), line(.gone, .pending), line(.knobbed, nil), line(.skateable, nil), line(.visited, nil)],
            ["The spot says so now.", "It's with the curators.", "Thanks for letting us know.", nil, nil],
        )
    }
}
