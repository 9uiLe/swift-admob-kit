import Foundation
import StoreKit

enum StoreDistribution {
    static func observation(for environment: AppStore.Environment) -> DistributionObservation {
        switch environment {
        case .production:
            .production
        case .sandbox:
            .sandbox
        case .xcode:
            .xcode
        default:
            .unknown
        }
    }

    /// Receipt file name used when `AppTransaction` cannot be read.
    /// `nil` means the file name is not evidence of distribution.
    static func observation(receiptLastPathComponent: String?) -> DistributionObservation? {
        switch receiptLastPathComponent {
        case "receipt":
            .production
        case "sandboxReceipt":
            .sandbox
        default:
            nil
        }
    }
}
