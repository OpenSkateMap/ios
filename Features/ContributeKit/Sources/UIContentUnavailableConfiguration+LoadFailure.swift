import ReviewKit
import UIKit

extension UIContentUnavailableConfiguration {
    /// A review list that couldn't load: why, and Try Again.
    static func loadFailure(_ title: String,
                            notice: ReviewSession.Notice,
                            retry: @escaping @MainActor () -> Void) -> UIContentUnavailableConfiguration {
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "wifi.exclamationmark")
        configuration.text = title
        configuration.secondaryText = notice.loadFailureMessage
        var button = UIButton.Configuration.filled()
        button.title = ContributeKitStrings.ReviewQueue.Failed.retry
        button.cornerStyle = .capsule
        configuration.button = button
        configuration.buttonProperties.primaryAction = UIAction { _ in retry() }
        return configuration
    }
}
