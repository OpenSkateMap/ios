import CustomDump
import NotificationsKit
import Testing
@testable import ProfileKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct NotificationSettingsModelTests {
    @Test
    func `a switch tapped twice offline goes back to what the server has`() async throws {
        let (asked, ask) = AsyncStream.makeStream(of: Void.self)
        let (failures, fail) = AsyncStream.makeStream(of: Void.self)
        var notifications = NotificationsManager.preview
        notifications.setTopic = { _, _ in
            ask.yield()
            for await _ in failures {
                break
            }
            throw CancellationError()
        }
        let topics = try await notifications.topics()
        notifications.cachedTopics = { topics }
        let model = NotificationSettingsModel(system: SystemAccess(), notifications: notifications)
        let id = try #require(model.topics.first).id
        var requests = asked.makeAsyncIterator()

        let off = Task { await model.set(id, isOn: false) }
        await requests.next()
        let on = Task { await model.set(id, isOn: true) }
        await requests.next()
        fail.yield()
        fail.yield()
        await off.value
        await on.value

        expectNoDifference(model.topics.first { $0.id == id }?.isOn, true)
        #expect(model.saveFailed)
    }

    @Test
    func `a change that went through after a later one failed is what the switch shows`() async throws {
        let (asked, ask) = AsyncStream.makeStream(of: Void.self)
        let (answers, answer) = AsyncStream.makeStream(of: Void.self)
        var notifications = NotificationsManager.preview
        let topics = try await notifications.topics()
        notifications.cachedTopics = { topics }
        notifications.setTopic = { [setTopic = notifications.setTopic] id, isOn in
            guard !isOn else {
                throw CancellationError()
            }
            ask.yield()
            for await _ in answers {
                break
            }
            return try await setTopic(id, isOn)
        }
        let model = NotificationSettingsModel(system: SystemAccess(), notifications: notifications)
        let id = try #require(model.topics.first).id
        var requests = asked.makeAsyncIterator()

        let off = Task { await model.set(id, isOn: false) }
        await requests.next()
        await model.set(id, isOn: true)
        expectNoDifference(model.topics.first { $0.id == id }?.isOn, true)
        answer.yield()
        await off.value

        expectNoDifference(model.topics.first { $0.id == id }?.isOn, false)
    }
}
