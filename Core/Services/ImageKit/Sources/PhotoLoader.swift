import FactoryKit
import Nuke
public import UIKit

@MainActor
public final class PhotoLoader {

    // MARK: Properties

    private(set) var loading: Task<Void, Never>?

    @LazyInjected(\.imagePipeline) private var pipeline
    @LazyInjected(\.photoURLBuilder) private var urls
    @LazyInjected(\.thumbHashRenderer) private var renderer

    private var shown: String?
    private var failed: String?

    // MARK: Lifecycle

    public init() { }

    isolated deinit {
        loading?.cancel()
    }

    // MARK: Functions

    public func cancel() {
        loading?.cancel()
        loading = nil
        shown = nil
        failed = nil
    }

    public func show(key: String?,
                     thumbhash: String?,
                     size: PhotoSize,
                     scale: CGFloat,
                     placeholder: UIImage? = nil,
                     in imageView: UIImageView) {
        let identity = [key ?? "", thumbhash ?? "", "\(size)", "\(scale)"].joined(separator: "|")
        guard identity != shown else {
            return
        }
        let isRetry = identity == failed
        failed = nil
        shown = identity
        loading?.cancel()
        let request = key.flatMap { urls.url(for: $0, size: size, scale: scale) }.map { ImageRequest.photo($0, size: size) }
        if let request, let cached = pipeline.cache[request] {
            imageView.image = cached.image
            return
        }
        if !isRetry {
            imageView.image = placeholder
        }
        guard request != nil || thumbhash != nil else {
            return
        }
        loading = Task { [weak self, weak imageView, pipeline, renderer] in
            if placeholder == nil, let thumbhash, let image = await renderer.image(base64: thumbhash), !Task.isCancelled {
                imageView?.image = image
            }
            guard let request else {
                return
            }
            let image = try? await pipeline.image(for: request)
            guard !Task.isCancelled else {
                return
            }
            guard let image else {
                self?.failed = identity
                self?.shown = nil
                return
            }
            imageView?.image = image
        }
    }
}
