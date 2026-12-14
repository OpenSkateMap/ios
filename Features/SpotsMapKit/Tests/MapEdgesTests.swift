import CustomDump
import Testing
import UIKit
@testable import SpotsMapKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MapEdgesTests {
    @Test
    func `the vertical bar can occupy either side, including opposite the camera`() {
        for top in [UIRectEdge.left, .right] {
            for safe in [
                UIEdgeInsets(top: 32, left: 72, bottom: 28, right: 30),
                UIEdgeInsets(top: 32, left: 30, bottom: 28, right: 72),
                UIEdgeInsets(top: 32, left: 72, bottom: 28, right: 72),
            ] {
                expectNoDifference(DiscoverSheetController.mapEdges(safeArea: safe, deviceTop: top, verticalBar: true), safe)
            }
        }
    }

    @Test
    func `landscape removes only a mirrored camera inset`() {
        let safe = UIEdgeInsets(top: 0, left: 62, bottom: 0, right: 62)
        expectNoDifference(
            DiscoverSheetController.mapEdges(safeArea: safe, deviceTop: .right, verticalBar: false),
            UIEdgeInsets(top: 0, left: 23, bottom: 23, right: 62),
        )
        expectNoDifference(
            DiscoverSheetController.mapEdges(safeArea: safe, deviceTop: .left, verticalBar: false),
            UIEdgeInsets(top: 0, left: 62, bottom: 23, right: 23),
        )
        let split = UIEdgeInsets(top: 32, left: 48, bottom: 30, right: 60)
        expectNoDifference(DiscoverSheetController.mapEdges(safeArea: split, deviceTop: .right, verticalBar: false), split)
    }
}
