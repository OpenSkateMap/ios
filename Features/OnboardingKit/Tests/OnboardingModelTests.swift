import CustomDump
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
@testable import OnboardingKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OnboardingModelTests {
    @Test
    func `the agent step is left out until the server is live`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots])

        withDependencies {
            $0.defaultDatabase = database
        } operation: {
            let hidden = OnboardingModel(store: .inMemory(), offersAgentStep: false)
            let shown = OnboardingModel(store: .inMemory(), offersAgentStep: true)

            expectNoDifference(hidden.index(of: .notifications), 3)
            expectNoDifference(shown.index(of: .agent), 3)
            expectNoDifference(shown.index(of: .notifications), 4)
        }
    }

    @Test
    func `skipping ends the introduction and marks it seen on this device`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots])
        let store = OnboardingStore.inMemory()

        withDependencies {
            $0.defaultDatabase = database
        } operation: {
            let model = OnboardingModel(store: store)

            model.finish()

            expectNoDifference(model.phase, .finished)
            expectNoDifference(store.isWelcomeSeen(), true)
        }
    }
}
