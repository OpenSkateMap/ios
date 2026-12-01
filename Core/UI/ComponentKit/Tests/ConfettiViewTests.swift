import Testing
import UIKit
@testable import ComponentKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConfettiViewTests {
    @Test
    func `an element outside a window bursts nothing, so the burst isn't counted`() {
        #expect(!ConfettiView.burst(from: UIView(frame: CGRect(x: 0, y: 0, width: 40, height: 40))))
    }
}
