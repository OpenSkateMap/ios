import APIClientKit
import CustomDump
import Foundation
import HTTPTypes
import OpenAPIRuntime
import SpotModelKit
import Testing
@testable import ContributionsKit

// MARK: - ContributorAPIManagerTests

@Suite(.timeLimit(.minutes(1)))
struct ContributorAPIManagerTests {
    private static let statsJSON = """
        {"ok":true,"data":{"points":65,"level":2,"levelPoints":50,"nextLevelPoints":150,"streakWeeks":3,\
        "bestStreakWeeks":4,"totalWeeks":9,"thisWeekCounted":true,"restWeeks":1,"typicalReviewHours":30.6,"checksSent":2}}
        """
    private static let checkJSON = """
        {"ok":true,"data":{"id":"c1","spotId":"s1","answer":"knobbed","createdAt":"2026-10-10T00:00:00.000Z",\
        "atSpot":true,"counted":false,"editId":"e1","editStatus":"pending"}}
        """

    /// What `call` sent, as "METHOD path body", and what it answered.
    private static func requests<Answer>(answering json: String,
                                         _ call: (ContributorAPIManager) async throws -> Answer) async throws
        -> (sent: [String], answer: Answer) {
        let (requests, sent) = AsyncStream<String>.makeStream()
        let api = ContributorAPIManager.live(credentials: .constant("token")) {
            Client.production(transport: RecordingTransport(json: json) { request, body in
                sent.yield("\(request.method) \(request.path ?? "") \(body)")
            }, middlewares: $0)
        }
        let answer = try await call(api)
        sent.finish()
        var lines = [String]()
        for await line in requests {
            lines.append(line)
        }
        return (lines, answer)
    }

    @Test
    func `stats ask in the given time zone and round the typical review to whole hours`() async throws {
        let (sent, stats) = try await Self.requests(answering: Self.statsJSON) { try await $0.stats("rider", "Europe/Lisbon") }

        expectNoDifference(sent, ["GET /v1/me/stats?timeZone=Europe%2FLisbon "])
        expectNoDifference(stats, ContributorStats(
            id: "rider",
            points: 65,
            level: 2,
            levelPoints: 50,
            nextLevelPoints: 150,
            streakWeeks: 3,
            bestStreakWeeks: 4,
            totalWeeks: 9,
            thisWeekCounted: true,
            restWeeks: 1,
            typicalReviewHours: 31,
            checksSent: 2,
        ))
    }

    @Test
    func `a check carries the answer and where it was made, and answers with its edit`() async throws {
        let (sent, result) = try await Self.requests(answering: Self.checkJSON) {
            try await $0.check("s1", .knobbed, SpotCheckLocation(latitude: 51.5, longitude: -0.12, accuracy: 12))
        }

        expectNoDifference(sent, [
            #"POST /v1/spots/s1/checks {"accuracy":12,"answer":"knobbed","latitude":51.5,"longitude":-0.12}"#
        ])
        expectNoDifference(result, SpotCheckResult(atSpot: true, counted: false, editID: "e1", editStatus: .pending))
    }

    @Test
    func `a check made away from the spot sends no location`() async throws {
        let (sent, _) = try await Self.requests(answering: Self.checkJSON) { try await $0.check("s1", .skateable, nil) }

        expectNoDifference(sent, [#"POST /v1/spots/s1/checks {"answer":"skateable"}"#])
    }

    @Test
    func `every answer has the API's spelling`() {
        expectNoDifference(
            SpotCheckAnswer.allCases.map { Components.Schemas.SpotCheckAnswer($0).rawValue },
            SpotCheckAnswer.allCases.map(\.rawValue),
        )
    }
}

// MARK: - RecordingTransport

private struct RecordingTransport: ClientTransport {
    let json: String
    let record: @Sendable (HTTPRequest, String) -> Void

    func send(_ request: HTTPRequest,
              body: HTTPBody?,
              baseURL _: URL,
              operationID _: String) async throws -> (HTTPResponse, HTTPBody?) {
        var sent = ""
        if let body {
            // WORKAROUND: The encoder writes keys in no fixed order; sorted, bodies compare by what they say.
            let object = try await JSONSerialization.jsonObject(with: Data(String(collecting: body, upTo: 1 << 16).utf8))
            sent = try String(
                decoding: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
                as: UTF8.self,
            )
        }
        record(request, sent)
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}
