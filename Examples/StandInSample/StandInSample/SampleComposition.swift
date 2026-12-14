import AdMobKitCore

#if canImport(GoogleMobileAds)
import AdMobKit
#endif

/// Composition root for the sample.
///
/// The session is created off. `configure()` enables the stand-in only when the
/// process was launched with `-AdMobKitStandIn` or `ADMOB_KIT_STAND_IN=1`.
/// This target links `AdMobKitCore` only, so the Google branch is not compiled
/// and Google Mobile Ads is not linked.
@MainActor
enum SampleComposition {
    static let session = AdSession()
    static let banner = AdSlot(rawValue: "home-banner")
    static let interstitial = AdSlot(rawValue: "level-complete")
    static let rewarded = AdSlot(rawValue: "reward")

    /// Google's public demo unit ids. The stand-in resolves to test ads anyway.
    static let policy = EnabledAdPolicy(
        adUnits: [
            banner: AdUnitConfiguration(
                format: .banner,
                productionAdUnitID: "ca-app-pub-3940256099942544/2435281174",
            ),
            interstitial: AdUnitConfiguration(
                format: .interstitial,
                productionAdUnitID: "ca-app-pub-3940256099942544/4411468910",
            ),
            rewarded: AdUnitConfiguration(
                format: .rewarded,
                productionAdUnitID: "ca-app-pub-3940256099942544/1712485313",
            ),
        ],
        environmentPolicy: .test,
        trackingAuthorizationPolicy: .disabled,
        consentRequirement: .assumedGranted,
    )

    static func configure() {
        if !AdComposition.useStandIn(on: session, policy: policy) {
            #if canImport(GoogleMobileAds)
            session.enable(policy, network: GoogleAdNetwork())
            GoogleAdInstaller.installBannerRenderer()
            #endif
        }
    }
}
