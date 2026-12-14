import Foundation

/// A distribution fact already parsed by an adapter. The core does not read StoreKit.
public enum DistributionObservation: Equatable, Hashable, Sendable {
    case production
    case sandbox
    case xcode
    case unknown
}

public enum ServingEnvironment: Equatable, Hashable, Sendable {
    case test
    case production
}

public enum AdUnitResolution {
    public static func resolveServingEnvironment(
        policy: AdEnvironmentPolicy,
        observation: DistributionObservation,
    ) -> ServingEnvironment {
        switch policy {
        case .test:
            return .test
        case .automatic:
            switch observation {
            case .production, .sandbox:
                return .production
            case .xcode, .unknown:
                return .test
            }
        }
    }

    static func resolvedAdUnitID(
        configuration: AdUnitConfiguration,
        environment: ServingEnvironment,
    ) -> String? {
        switch environment {
        case .test:
            GoogleDemoAdUnit.id(for: configuration.format)
        case .production:
            validProductionAdUnitID(configuration.productionAdUnitID)
                ? configuration.productionAdUnitID
                : nil
        }
    }

    static func validProductionAdUnitID(_ value: String) -> Bool {
        value.hasPrefix("ca-app-pub-") && value.contains("/")
    }
}

enum GoogleDemoAdUnit {
    static func id(for format: AdFormat) -> String {
        switch format {
        case .banner:
            "ca-app-pub-3940256099942544/2435281174"
        case .interstitial:
            "ca-app-pub-3940256099942544/4411468910"
        case .rewarded:
            "ca-app-pub-3940256099942544/1712485313"
        case .rewardedInterstitial:
            "ca-app-pub-3940256099942544/6978759866"
        }
    }
}

extension FrequencyPolicy {
    static func limit(_ policy: FrequencyPolicy) -> Int? {
        switch policy {
        case .unlimited:
            nil
        case .atMostPerSession(let raw):
            max(0, raw)
        }
    }
}
