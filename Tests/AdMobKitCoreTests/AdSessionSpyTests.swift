@testable import AdMobKitCore
import XCTest

@MainActor
final class AdSessionSpyTests: XCTestCase {
    private let fullscreen = AdSlot(rawValue: "fullscreen")

    func testAdsOffDoesNotCallTheNetwork() async {
        let spy = SpyNetwork()
        let session = AdSession(network: spy)
        await session.prepare()
        let load = await session.load(fullscreen)
        let present = await session.present(fullscreen)
        await session.presentPrivacyOptions()
        XCTAssertEqual(spy.calls, [], InvariantID.portObeysDecision.rawValue)
        XCTAssertEqual(load, .notServed(.adsOff), InvariantID.offNoServe.rawValue)
        XCTAssertEqual(present, .notServed(.adsOff))
        XCTAssertEqual(session.servingStatus, .off)
        XCTAssertNil(session.bannerAuthorization(for: fullscreen))
    }

    func testPrepareWhileOffIssuesNoDirective() async {
        let spy = SpyNetwork()
        let session = AdSession(network: spy)
        await session.prepare()
        await session.prepare()
        XCTAssertEqual(spy.calls, [], InvariantID.prepareOffIsNop.rawValue)
    }

    func testLinkedButOffStillIssuesNoCalls() async {
        let spy = SpyNetwork()
        let session = AdSession(network: spy)
        await session.prepare()
        _ = await session.load(fullscreen)
        XCTAssertEqual(spy.calls, [], InvariantID.portObeysDecision.rawValue)
    }

    func testFailedConsentDoesNotSpinOrStartTheSDK() async {
        let spy = SpyNetwork()
        spy.consent = .failed
        let session = AdSession(policy: requiredPolicy(), network: spy)
        await session.prepare()
        XCTAssertEqual(spy.calls, ["gatherConsentForm"], InvariantID.prepareAttemptIsFinite.rawValue)
        XCTAssertEqual(session.servingStatus, .preparing)
        await session.prepare()
        XCTAssertEqual(
            spy.calls,
            ["gatherConsentForm", "gatherConsentForm"],
            InvariantID.prepareAttemptIsFinite.rawValue,
        )
        XCTAssertFalse(spy.calls.contains("startSDK"), InvariantID.sdkAfterConsent.rawValue)
    }

    func testDeniedConsentRequestsTrackingButNotAds() async {
        let spy = SpyNetwork()
        spy.consent = .denied(privacyOptionsRequired: true)
        let session = AdSession(policy: requiredPolicy(), network: spy)
        await session.prepare()
        XCTAssertEqual(spy.calls, ["gatherConsentForm", "requestTrackingAuthorization"])
        XCTAssertEqual(session.servingStatus, .denied)
        let load = await session.load(fullscreen)
        XCTAssertEqual(load, .notServed(.consentDenied), InvariantID.consentBeforeRequest.rawValue)
        XCTAssertFalse(spy.calls.contains("requestLoad"))
        XCTAssertFalse(spy.calls.contains("startSDK"))
    }

    func testAdFreeSuppressesConsentAndRequests() async {
        let spy = SpyNetwork()
        let session = AdSession(policy: requiredPolicy(), network: spy)
        session.updateEntitlement(.adFree)
        await session.prepare()
        let load = await session.load(fullscreen)
        XCTAssertEqual(spy.calls, [], InvariantID.adFreeNoInventory.rawValue)
        XCTAssertEqual(load, .notServed(.adFree))
        XCTAssertEqual(session.servingStatus, .adFree)
    }

    func testReadyPathUsesDemoIDsForAnUnknownDistribution() async {
        let spy = SpyNetwork()
        spy.distribution = .unknown
        let session = AdSession(policy: requiredPolicy(), network: spy)
        await session.prepare()
        XCTAssertEqual(
            spy.calls,
            ["gatherConsentForm", "requestTrackingAuthorization", "observeDistribution", "startSDK"],
        )
        let load = await session.load(fullscreen)
        XCTAssertEqual(load, .loaded)
        XCTAssertEqual(spy.lastLoad?.adUnitID, GoogleDemoAdUnit.id(for: .interstitial), InvariantID.unknownEnvironmentIsTest.rawValue)
        spy.present = .rewarded(amount: 5)
        let present = await session.present(fullscreen)
        XCTAssertEqual(present, .rewarded(amount: 5))
        XCTAssertEqual(spy.calls.last, "requestPresent")
    }

    func testAssumedTestPolicySkipsConsentTrackingAndDistribution() async {
        let spy = SpyNetwork()
        let session = AdSession(
            policy: EnabledAdPolicy(
                adUnits: [fullscreen: AdUnitConfiguration(format: .interstitial, productionAdUnitID: "ca-app-pub-example/fullscreen")],
                environmentPolicy: .test,
                trackingAuthorizationPolicy: .disabled,
                consentRequirement: .assumedGranted,
            ),
            network: spy,
        )
        await session.prepare()
        XCTAssertEqual(spy.calls, ["startSDK"])
        XCTAssertEqual(session.servingStatus, .ready)
    }

    func testMissingAdapterDoesNotPretendToLoad() async {
        let session = AdSession()
        session.enable(requiredPolicy())
        await session.prepare()
        let load = await session.load(fullscreen)
        XCTAssertEqual(load, .notServed(.adapterMissing), InvariantID.portObeysDecision.rawValue)
    }

    func testDisableDropsFurtherCalls() async {
        let spy = SpyNetwork()
        let session = AdSession(policy: requiredPolicy(), network: spy)
        await session.prepare()
        let before = spy.calls.count
        session.disable()
        await session.prepare()
        _ = await session.load(fullscreen)
        await session.presentPrivacyOptions()
        XCTAssertEqual(spy.calls.count, before, InvariantID.offNoServe.rawValue)
    }

    func testConcurrentPrepareJoinsTheInFlightAttempt() async {
        let spy = SpyNetwork()
        spy.holdConsent = true
        let session = AdSession(policy: requiredPolicy(), network: spy)
        async let first: Void = session.prepare()
        async let second: Void = session.prepare()
        for _ in 0..<1000 where !spy.consentHeld {
            await Task.yield()
        }
        XCTAssertTrue(spy.consentHeld)
        spy.releaseConsent()
        _ = await (first, second)
        XCTAssertEqual(spy.calls.filter { $0 == "gatherConsentForm" }.count, 1, InvariantID.prepareAttemptIsFinite.rawValue)
    }

    private func requiredPolicy() -> EnabledAdPolicy {
        EnabledAdPolicy(
            adUnits: [
                fullscreen: AdUnitConfiguration(format: .interstitial, productionAdUnitID: "ca-app-pub-example/fullscreen"),
            ],
            environmentPolicy: .automatic,
            trackingAuthorizationPolicy: .requestAfterConsent,
            consentRequirement: .required,
            frequency: .atMostPerSession(1),
        )
    }
}

@MainActor
final class SpyNetwork: AdNetworkPort {
    var calls: [String] = []
    var consent = ConsentFormResult.allowed(privacyOptionsRequired: false)
    var distribution = DistributionObservation.unknown
    var load = LoadResult.loaded
    var present = PresentResult.completed
    var sdk = SDKStartResult.started
    var lastLoad: LoadAuthorization?
    var holdConsent = false
    private(set) var consentHeld = false
    private var consentGate: CheckedContinuation<Void, Never>?

    func gatherConsentForm() async -> ConsentFormResult {
        calls.append("gatherConsentForm")
        if holdConsent {
            await withCheckedContinuation { continuation in
                consentGate = continuation
                consentHeld = true
            }
        }
        return consent
    }

    func releaseConsent() {
        consentGate?.resume()
        consentGate = nil
    }

    func requestTrackingAuthorization() async {
        calls.append("requestTrackingAuthorization")
    }

    func observeDistribution() async -> DistributionObservation {
        calls.append("observeDistribution")
        return distribution
    }

    func startSDK() async -> SDKStartResult {
        calls.append("startSDK")
        return sdk
    }

    func requestLoad(_ authorization: LoadAuthorization) async -> LoadResult {
        calls.append("requestLoad")
        lastLoad = authorization
        return load
    }

    func requestPresent(_ authorization: PresentAuthorization) async -> PresentResult {
        calls.append("requestPresent")
        return present
    }

    func presentPrivacyOptions() async -> PrivacyOptionsResult {
        calls.append("presentPrivacyOptions")
        return .stillAllowed(privacyOptionsRequired: false)
    }
}
