import CustomDump
import FactoryKit
import LocationKit
import Testing
@testable import OnboardingKit

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OnboardingModelTests {
    private static func location(_ permission: LocationPermission) -> LocationManager {
        LocationManager {
            permission
        } currentFix: {
            throw LocationError.denied
        } lastLocation: {
            nil
        }
    }

    @Test
    func `the agent step is left out until the server is live`() {
        let hidden = OnboardingModel(store: .inMemory(), offersAgentStep: false)
        let shown = OnboardingModel(store: .inMemory(), offersAgentStep: true)

        expectNoDifference(hidden.index(of: .notifications), 3)
        expectNoDifference(shown.index(of: .agent), 3)
        expectNoDifference(shown.index(of: .notifications), 4)
    }

    @Test
    func `the map step offers Allow Location only while iOS hasn't asked`() async {
        Container.shared.manager.push()
        defer { Container.shared.manager.pop() }
        var phases = [OnboardingModel.Phase]()

        for permission in [LocationPermission.notAsked, .allowed, .denied] {
            Container.shared.locationManager.register { Self.location(permission) }
            let model = OnboardingModel(store: .inMemory())
            await model.next()
            phases.append(model.phase)
        }

        expectNoDifference(phases, [.location(canAsk: true), .location(canAsk: false), .location(canAsk: false)])
    }

    @Test
    func `skipping ends the introduction and marks it seen on this device`() {
        let store = OnboardingStore.inMemory()
        let model = OnboardingModel(store: store)

        model.finish()

        expectNoDifference(model.phase, .finished)
        expectNoDifference(store.isWelcomeSeen(), true)
    }
}
