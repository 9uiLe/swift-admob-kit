@testable import AdMobKitCore
import XCTest

final class AdUnitResolutionTests: XCTestCase {
    func testUnknownAndXcodeUseTestAdsAndDistributedBuildsUseProduction() {
        for observation in [DistributionObservation.production, .sandbox, .xcode, .unknown] {
            switch observation {
            case .production, .sandbox:
                XCTAssertEqual(
                    AdUnitResolution.resolveServingEnvironment(policy: .automatic, observation: observation),
                    .production,
                    InvariantID.unknownEnvironmentIsTest.rawValue,
                )
            case .xcode, .unknown:
                XCTAssertEqual(
                    AdUnitResolution.resolveServingEnvironment(policy: .automatic, observation: observation),
                    .test,
                    InvariantID.unknownEnvironmentIsTest.rawValue,
                )
            }
            XCTAssertEqual(
                AdUnitResolution.resolveServingEnvironment(policy: .test, observation: observation),
                .test,
                "A test policy ignores \(observation) so there is no force-production switch.",
            )
        }
    }

    func testInvalidProductionIDsAreRefused() {
        let unit = AdUnitConfiguration(format: .interstitial, productionAdUnitID: "not-a-unit")
        XCTAssertNil(AdUnitResolution.resolvedAdUnitID(configuration: unit, environment: .production))
        XCTAssertEqual(
            AdUnitResolution.resolvedAdUnitID(configuration: unit, environment: .test),
            GoogleDemoAdUnit.id(for: .interstitial),
        )
    }

    func testDemoIDsAreThePublicGoogleSamples() {
        XCTAssertEqual(GoogleDemoAdUnit.id(for: .banner), "ca-app-pub-3940256099942544/2435281174")
        XCTAssertEqual(GoogleDemoAdUnit.id(for: .interstitial), "ca-app-pub-3940256099942544/4411468910")
        XCTAssertEqual(GoogleDemoAdUnit.id(for: .rewarded), "ca-app-pub-3940256099942544/1712485313")
        XCTAssertEqual(
            GoogleDemoAdUnit.id(for: .rewardedInterstitial),
            "ca-app-pub-3940256099942544/6978759866",
        )
    }

    func testNegativeFrequencyIsZero() {
        XCTAssertEqual(FrequencyPolicy.limit(.atMostPerSession(-4)), 0)
        XCTAssertEqual(FrequencyPolicy.limit(.atMostPerSession(2)), 2)
        XCTAssertNil(FrequencyPolicy.limit(.unlimited))
    }
}
