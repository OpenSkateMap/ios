import FactoryKit
import Foundation
import LibraryMatchKit
import LocationKit
import NotificationsKit
import Observation
import UIKit

// MARK: - OnboardingModel

/// The introduction, one step at a time: what the app is, the map, adding a spot, your agent and notifications. Each permission is asked only from its step's button, and the flow goes on whatever the answer.
@MainActor
@Observable
final class OnboardingModel {

    // MARK: Types

    enum Step: CaseIterable {
        case welcome
        case location
        case shots
        case agent
        case notifications
    }

    enum Phase: Equatable {
        case welcome
        /// `canAsk`: iOS hasn't asked about location yet.
        case location(canAsk: Bool)
        /// `canAsk`: photo access hasn't been asked and From Your Photos is on.
        case shots(canAsk: Bool)
        case agent
        /// `canAsk`: iOS hasn't asked about notifications yet.
        case notifications(canAsk: Bool)
        case finished

        // MARK: Computed Properties

        var step: Step? {
            switch self {
            case .welcome: .welcome
            case .location: .location
            case .shots: .shots
            case .agent: .agent
            case .notifications: .notifications
            case .finished: nil
            }
        }
    }

    // MARK: Static Properties

    /// Off until the MCP server is live; the agent step is skipped while it is.
    static let offersAgentStep = true

    static let mcpServerURL = URL(string: "https://api.openskatemap.app/mcp")

    // MARK: Properties

    private(set) var phase = Phase.welcome
    /// The location prompt is up: the step's button waits.
    private(set) var isLocating = false

    @ObservationIgnored private let store: OnboardingStore
    @ObservationIgnored @LazyInjected(\.locationManager) private var locationManager
    @ObservationIgnored @LazyInjected(\.libraryMatchSession) private var libraryMatches
    @ObservationIgnored @LazyInjected(\.notificationsManager) private var notifications

    private let steps: [Step]

    // MARK: Lifecycle

    init(store: OnboardingStore, offersAgentStep: Bool = OnboardingModel.offersAgentStep) {
        self.store = store
        steps = Step.allCases.filter { $0 != .agent || offersAgentStep }
    }

    // MARK: Static Functions

    /// The app goes inactive while a system prompt is up and active again once it's answered.
    private static func systemPromptAnswered() async {
        let center = NotificationCenter.default
        for await _ in center.notifications(named: UIApplication.willResignActiveNotification) {
            break
        }
        for await _ in center.notifications(named: UIApplication.didBecomeActiveNotification) {
            break
        }
    }

    // MARK: Functions

    /// Where `step` sits among the steps shown, so a page knows which way to slide.
    func index(of step: Step) -> Int {
        steps.firstIndex(of: step) ?? 0
    }

    /// Continue from a step that asks nothing.
    func next() async {
        guard let step = phase.step, let index = steps.firstIndex(of: step) else {
            return
        }
        if index + 1 < steps.count {
            await enter(steps[index + 1])
        } else {
            finish()
        }
    }

    /// Asks for location while in use (iOS prompts only the first time), then moves on whatever the answer.
    func allowLocation() async {
        isLocating = true
        _ = try? await locationManager.currentLocation()
        isLocating = false
        await next()
    }

    /// Find My Shots: iOS asks for photo access; once answered the flow goes on while the library is scanned.
    func findMyShots() async {
        let libraryMatches = libraryMatches
        Task {
            await libraryMatches.findMyShots()
        }
        for await access in Observations({ libraryMatches.access }) where access != nil && access != .notDetermined {
            break
        }
        await next()
    }

    /// Asks for notifications, then ends the introduction whatever the answer.
    func turnOnNotifications() async {
        let notifications = notifications
        let (answered, answer) = AsyncStream<Void>.makeStream()
        // INVARIANT: the request also waits for the push token, which can come long after the answer.
        Task {
            _ = await notifications.requestPermission()
            answer.yield()
        }
        let watching = Task {
            await Self.systemPromptAnswered()
            answer.yield()
        }
        for await _ in answered {
            break
        }
        watching.cancel()
        finish()
    }

    /// Skip, or the last step done: seen on this device, so it won't show again unless replayed.
    func finish() {
        store.setWelcomeSeen(true)
        phase = .finished
    }

    private func enter(_ step: Step) async {
        switch step {
        case .welcome:
            phase = .welcome

        case .location:
            phase = .location(canAsk: await locationManager.permission() == .notAsked)

        case .shots:
            await libraryMatches.resolveAccess()
            phase = .shots(canAsk: libraryMatches.isEnabled && libraryMatches.access == .notDetermined)

        case .agent:
            phase = .agent

        case .notifications:
            phase = .notifications(canAsk: await notifications.permission() == .notAsked)
        }
    }
}
