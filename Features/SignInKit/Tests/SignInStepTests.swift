import AccountKit
import AnalyticsKit
import CustomDump
import Foundation
import Testing
@testable import SignInKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SignInStepTests {

    // MARK: Types

    private typealias Step = AnalyticsEvent.SignInStep

    // MARK: Functions

    @Test
    func `a notice is a failure, none is a cancel, and signing in sends nothing`() {
        expectNoDifference(Step(endingIn: .signedOut(notice: .offline)), .failed(reason: "offline"))
        expectNoDifference(Step(endingIn: .signedOut(notice: nil)), .canceled)
        expectNoDifference(Step(endingIn: .signedIn(.preview)), nil)
    }

    @Test
    func `an email failure is named by its case, and an unknown error never by its contents`() {
        expectNoDifference(Step(emailError: AuthAPIError.rejected), .failed(reason: "rejected"))
        expectNoDifference(Step(emailError: CancellationError()), nil)
        let unknown = NSError(domain: "skater@example.com", code: 1)
        expectNoDifference(Step(emailError: unknown), .failed(reason: "NSError"))
    }
}
