public import Foundation

// MARK: - FeaturePrint

/// Vision's feature print of a photo: two photos of the same shot are close however they were resized or re-encoded.
public struct FeaturePrint: Equatable, Sendable {

    // MARK: Computed Properties

    public var data: Data {
        vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: Properties

    public var vector: [Float]

    // MARK: Lifecycle

    public init(vector: [Float]) {
        self.vector = vector
    }

    public init(data: Data) {
        vector = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    // MARK: Functions

    /// Vision's own measure (`FeaturePrintObservation.distance(to:)`), the squared Euclidean distance: checked equal on
    /// revision 2. Infinite between prints of different lengths, which are never alike.
    public func distance(to other: FeaturePrint) -> Double {
        guard vector.count == other.vector.count, !vector.isEmpty else {
            return .infinity
        }
        var sum = Float(0)
        for index in vector.indices {
            let difference = vector[index] - other.vector[index]
            sum += difference * difference
        }
        return Double(sum)
    }
}
