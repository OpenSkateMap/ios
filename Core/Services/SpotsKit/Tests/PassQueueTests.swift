import Testing
@testable import SpotsKit

@Suite(.timeLimit(.minutes(1)))
struct PassQueueTests {
    @Test
    func `every caller that joins is answered, even before the pass has begun`() async {
        let queue = PassQueue<Int>()

        let answers = await withTaskGroup(of: Int.self) { group in
            for _ in 0..<200 {
                group.addTask { await queue.run(joining: true) { 1 } }
            }
            return await group.reduce(0, +)
        }

        #expect(answers == 200)
    }
}
