import APIClientKit
import CustomDump
import Foundation
import SpotModelKit
import Testing
@testable import SpotsKit

@Suite(.timeLimit(.minutes(1)))
struct SpotsAPIManagerTests {
    private static func row(cover: String) throws -> Components.Schemas.SpotIndexRow {
        try JSONDecoder().decode(Components.Schemas.SpotIndexRow.self, from: Data("""
            {"id":"s1","title":"Ledges","kind":"street","condition":"skateable","cityId":null,"latitude":51.5,\
            "longitude":-0.12,"version":3,"cover":\(cover),"obstacles":[]}
            """.utf8))
    }

    @Test
    func `an older server's index row without a photo count counts its cover as one photo`() throws {
        let covered = try Self.row(cover: #"{"key":"photos/a.jpg","width":4,"height":3,"thumbhash":"abc"}"#)
        let bare = try Self.row(cover: "null")

        expectNoDifference([SpotIndex(covered).photoCount, SpotIndex(bare).photoCount], [1, 0])
    }
}
