import CoreGraphics
import CustomDump
import SpotModelKit
import Testing
@testable import ComponentKit

/// The expected numbers come from the design's reference implementation, run on the same ids at 168 × 132 pt.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SpotArtTests {

    private static let size = CGSize(width: 168, height: 132)
    private static let id = "seed-house-of-vans"

    private static func rounded(_ points: [CGPoint]) -> [[Double]] {
        points.map { [($0.x * 1e6).rounded() / 1e6, ($0.y * 1e6).rounded() / 1e6] }
    }

    @Test
    func `a spot's seed is FNV-1a over its id's UTF-8 bytes`() {
        expectNoDifference(
            ["spot", Self.id, "0198a000-0000-7000-8000-000000000001", "Maçka"].map(SpotArt.seed(for:)),
            [587_593_341, 141_327_830, 1_510_767_118, 3_202_604_825],
        )
    }

    @Test
    func `the draws are mulberry32's, in unsigned 32-bit arithmetic`() {
        var random = SpotArtRandom(seed: SpotArt.seed(for: "spot"))
        let draws = (0..<3).map { _ in random.next() }
        expectNoDifference(draws, [0.39332377235405147, 0.5475602715741843, 0.22178410389460623])
    }

    @Test
    func `street's kerb steps up where its two draws put it`() {
        guard case .polygon(let points) = SpotArt.mark(.street, seed: SpotArt.seed(for: Self.id), size: Self.size) else {
            Issue.record("Street draws a polygon")
            return
        }
        expectNoDifference(Self.rounded(points), [
            [0, 132],
            [0, 87.97244],
            [75.800316, 87.97244],
            [75.800316, 61.57244],
            [168, 61.57244],
            [168, 132],
        ])
    }

    @Test
    func `plaza's solid slab is the cell under the point below the centre`() {
        guard case .paving(let joints, let slab) = SpotArt.mark(.plaza, seed: SpotArt.seed(for: Self.id), size: Self.size) else {
            Issue.record("Plaza draws paving")
            return
        }
        expectNoDifference(joints.count, 11)
        expectNoDifference(
            Self.rounded([slab.origin, CGPoint(x: slab.width, y: slab.height)]),
            [[76.74093, 36.334075], [42.882925, 42.882925]],
        )
    }

    @Test
    func `park's two fences take the next two draws as their phases, and DIY cuts five corners`() {
        let seed = SpotArt.seed(for: Self.id)
        expectNoDifference(
            SpotArt.mark(.park, seed: seed, size: Self.size),
            .chainLink(pitch: 0.34 * 132, width: 0.05 * 132, phases: [0.4145107273943722, 0.3307235243264586]),
        )
        guard case .polygon(let corners) = SpotArt.mark(.diy, seed: seed, size: Self.size) else {
            Issue.record("DIY draws a polygon")
            return
        }
        expectNoDifference(Self.rounded(corners), [
            [144.427027, 60.554512],
            [95.513555, 109.89077],
            [50.38517, 91.369419],
            [48.051947, 42.775411],
            [105.965216, 30.548035],
        ])
    }

    @Test
    func `the same spot keeps its mark at another size, scaled with the height`() {
        let seed = SpotArt.seed(for: Self.id)
        guard case .polygon(let small) = SpotArt.mark(.street, seed: seed, size: Self.size),
              case .polygon(let large) = SpotArt.mark(.street, seed: seed, size: CGSize(width: 336, height: 264)) else {
            Issue.record("Street draws a polygon")
            return
        }
        expectNoDifference(Self.rounded(large), Self.rounded(small.map { CGPoint(x: $0.x * 2, y: $0.y * 2) }))
    }
}
