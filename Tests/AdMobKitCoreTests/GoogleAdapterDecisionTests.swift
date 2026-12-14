@testable import AdMobKitCore
import XCTest

@MainActor
final class GoogleAdapterDecisionTests: XCTestCase {
    func testConsentAndPrivacyMapFromTheSameSignals() {
        XCTAssertEqual(
            GoogleAdapterDecisions.consentFormResult(canRequestAds: true, privacyOptionsRequired: true),
            .allowed(privacyOptionsRequired: true),
        )
        XCTAssertEqual(
            GoogleAdapterDecisions.consentFormResult(canRequestAds: false, privacyOptionsRequired: false),
            .denied(privacyOptionsRequired: false),
        )
        XCTAssertEqual(
            GoogleAdapterDecisions.privacyOptionsResult(canRequestAds: true, privacyOptionsRequired: false),
            .stillAllowed(privacyOptionsRequired: false),
        )
        XCTAssertEqual(
            GoogleAdapterDecisions.privacyOptionsResult(canRequestAds: false, privacyOptionsRequired: true),
            .denied(privacyOptionsRequired: true),
        )
    }

    func testBannerIsNotAFullscreenLoad() {
        XCTAssertEqual(GoogleAdapterDecisions.fullScreenLoad(for: .banner), .notRequested)
        XCTAssertEqual(GoogleAdapterDecisions.fullScreenLoad(for: .interstitial), .interstitial)
        XCTAssertEqual(GoogleAdapterDecisions.fullScreenLoad(for: .rewarded), .rewarded)
        XCTAssertEqual(GoogleAdapterDecisions.fullScreenLoad(for: .rewardedInterstitial), .rewardedInterstitial)
    }

    func testDismissAndRewardMapping() {
        XCTAssertEqual(GoogleAdapterDecisions.dismissedFullScreen(impressionRecorded: true), .completed)
        XCTAssertEqual(GoogleAdapterDecisions.dismissedFullScreen(impressionRecorded: false), .dismissed)
        XCTAssertEqual(
            GoogleAdapterDecisions.presentResult(outcome: .completed, rewardAmount: 5),
            .rewarded(amount: 5),
        )
        XCTAssertEqual(
            GoogleAdapterDecisions.presentResult(outcome: .failed, rewardAmount: nil),
            .failed,
        )
        XCTAssertEqual(
            GoogleAdapterDecisions.presentResult(outcome: .dismissed, rewardAmount: nil),
            .dismissed,
        )
    }

    func testStartupDisablesMediationBeforeStart() async {
        XCTAssertTrue(GoogleAdapterDecisions.disablesMediationInitialization)
        let sdk = StartupSpy()
        let result = await GoogleSDKStartup.start(sdk)
        XCTAssertEqual(result, .started)
        XCTAssertEqual(sdk.calls, ["disableMediation", "start"])
    }

    func testBannerLoadDoesNotCallTheClient() async {
        let client = LoadSpy()
        let slot = AdSlot(rawValue: "home-banner")
        let result = await GoogleLoadDispatch.load(
            slot: slot,
            format: .banner,
            adUnitID: "ca-app-pub-3940256099942544/2435281174",
            client: client,
        )
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(client.calls, [])
    }

    func testFullscreenLoadNamesTheMatchingMethod() async {
        let client = LoadSpy()
        let slot = AdSlot(rawValue: "level-complete")
        let unit = "ca-app-pub-3940256099942544/4411468910"
        let loaded = await GoogleLoadDispatch.load(slot: slot, format: .interstitial, adUnitID: unit, client: client)
        XCTAssertEqual(loaded, .loaded)
        XCTAssertEqual(client.calls, ["interstitial:\(slot.rawValue):\(unit)"])

        client.calls = []
        client.fail = true
        let failed = await GoogleLoadDispatch.load(slot: slot, format: .rewarded, adUnitID: unit, client: client)
        XCTAssertEqual(failed, .failed)
        XCTAssertEqual(client.calls, ["rewarded:\(slot.rawValue):\(unit)"])
    }
}

@MainActor
private final class StartupSpy: GoogleMobileAdsStarting {
    var calls: [String] = []

    func disableMediationInitialization() {
        calls.append("disableMediation")
    }

    func start() async {
        calls.append("start")
    }
}

@MainActor
private final class LoadSpy: GoogleFullScreenLoading {
    var calls: [String] = []
    var fail = false

    func loadInterstitial(slot: AdSlot, adUnitID: String) async throws {
        calls.append("interstitial:\(slot.rawValue):\(adUnitID)")
        if fail { throw LoadSpyError.failed }
    }

    func loadRewarded(slot: AdSlot, adUnitID: String) async throws {
        calls.append("rewarded:\(slot.rawValue):\(adUnitID)")
        if fail { throw LoadSpyError.failed }
    }

    func loadRewardedInterstitial(slot: AdSlot, adUnitID: String) async throws {
        calls.append("rewardedInterstitial:\(slot.rawValue):\(adUnitID)")
        if fail { throw LoadSpyError.failed }
    }
}

private enum LoadSpyError: Error {
    case failed
}
