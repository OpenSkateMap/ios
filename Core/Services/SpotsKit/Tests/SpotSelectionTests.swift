import CustomDump
import Testing
@testable import SpotsKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SpotSelectionTests {
    @Test
    func `an edit asked for a spot waits through its own selection and goes with another's`() {
        let selection = SpotSelection(spotID: "a")
        selection.editRequest = SpotSelection.EditRequest(spotID: "b", libraryPhotoIDs: ["asset"])

        selection.spotID = "b"
        expectNoDifference(selection.editRequest?.libraryPhotoIDs, ["asset"])
        selection.spotID = "b"
        expectNoDifference(selection.editRequest?.spotID, "b")

        selection.spotID = "c"
        expectNoDifference(selection.editRequest, nil)
    }
}
