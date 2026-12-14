@testable import AdMobKitCore
import XCTest

final class AdServingStateTests: XCTestCase {
    private let fullscreen = AdSlot(rawValue: "fullscreen")
    private let banner = AdSlot(rawValue: "banner")

    func testUnknownEnvironmentResolvesToADemoUnit() {
        var state = AdServingState()
        state.enable(policy(environment: .automatic, frequency: .unlimited))
        driveToReady(&state, observation: .unknown)
        guard case .permit(let authorization) = state.requestLoad(fullscreen) else {
            return XCTFail(InvariantID.unknownEnvironmentIsTest.rawValue)
        }
        XCTAssertEqual(authorization.adUnitID, GoogleDemoAdUnit.id(for: .interstitial))
    }

    func testSandboxAndProductionUseTheHostUnit() {
        for observation in [DistributionObservation.sandbox, .production] {
            var state = AdServingState()
            state.enable(policy(environment: .automatic, frequency: .unlimited))
            driveToReady(&state, observation: observation)
            guard case .permit(let authorization) = state.requestLoad(fullscreen) else {
                return XCTFail("\(observation) should load")
            }
            XCTAssertEqual(authorization.adUnitID, "ca-app-pub-example/fullscreen")
        }
    }

    func testTestPolicyIgnoresAProductionObservation() {
        var state = AdServingState()
        state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .unlimited))
        driveToReady(&state, observation: .production)
        guard case .permit(let authorization) = state.requestLoad(fullscreen) else {
            return XCTFail(InvariantID.unknownEnvironmentIsTest.rawValue)
        }
        XCTAssertEqual(authorization.adUnitID, GoogleDemoAdUnit.id(for: .interstitial))
        XCTAssertFalse(state.beginPrepare() == .resolveEnvironment)
    }

    func testStaleLoadCannotFillInventory() {
        var state = AdServingState()
        state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .unlimited))
        driveToReady(&state)
        guard case .permit(let authorization) = state.requestLoad(fullscreen) else {
            return XCTFail("load should start")
        }
        state.updateEntitlement(.adFree)
        let accepted = state.applyLoadResult(slot: fullscreen, generation: authorization.generation, result: .loaded)
        XCTAssertFalse(accepted, InvariantID.staleLoad.rawValue)
        XCTAssertNotEqual(state.slots[fullscreen]?.phase, .loaded)
        XCTAssertNotEqual(state.slots[fullscreen]?.phase, .loading)
    }

    func testFailedPresentationDoesNotSpendTheCap() {
        var state = AdServingState()
        state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .atMostPerSession(1)))
        driveToReady(&state)
        XCTAssertNotNil(permitLoad(&state))
        state.applyLoadResult(slot: fullscreen, generation: state.slots[fullscreen]?.loadGeneration ?? 0, result: .loaded)
        guard case .permit(let authorization) = state.requestPresent(fullscreen) else {
            return XCTFail("present should start")
        }
        state.applyPresentResult(slot: fullscreen, generation: authorization.generation, result: .failed)
        XCTAssertEqual(state.slots[fullscreen]?.shows, 0, InvariantID.failDoesNotSpendCap.rawValue)
        XCTAssertNotNil(permitLoad(&state), InvariantID.failDoesNotSpendCap.rawValue)
    }

    func testFiniteCapStopsAnotherShowAndUnlimitedDoesNot() {
        var capped = AdServingState()
        capped.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .atMostPerSession(1)))
        driveToReady(&capped)
        completeShow(&capped)
        XCTAssertEqual(capped.requestLoad(fullscreen), .deny(.frequencyCapReached), InvariantID.frequency.rawValue)

        var open = AdServingState()
        open.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .unlimited))
        driveToReady(&open)
        completeShow(&open)
        XCTAssertNotEqual(open.requestLoad(fullscreen), .deny(.frequencyCapReached), InvariantID.frequency.rawValue)
    }

    func testZeroAndNegativeCapsBlockTheFirstLoad() {
        for frequency in [FrequencyPolicy.atMostPerSession(0), .atMostPerSession(-2)] {
            var state = AdServingState()
            state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: frequency))
            driveToReady(&state)
            XCTAssertEqual(state.requestLoad(fullscreen), .deny(.frequencyCapReached), InvariantID.frequency.rawValue)
        }
    }

    func testPrivacyRevokeDropsALoadedAd() {
        var state = AdServingState()
        state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .unlimited))
        driveToReady(&state)
        _ = permitLoad(&state)
        state.applyLoadResult(slot: fullscreen, generation: state.slots[fullscreen]?.loadGeneration ?? 0, result: .loaded)
        state.applyPrivacyOptions(.denied(privacyOptionsRequired: true))
        XCTAssertEqual(state.consent, .denied, InvariantID.revokeDropsInventory.rawValue)
        XCTAssertEqual(state.slots[fullscreen]?.phase, .idle)
        XCTAssertEqual(state.requestPresent(fullscreen), .deny(.consentDenied))
    }

    func testSecondLoadWhileLoadingIsRejected() {
        var state = AdServingState()
        state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .unlimited))
        driveToReady(&state)
        XCTAssertNotNil(permitLoad(&state))
        XCTAssertEqual(state.requestLoad(fullscreen), .deny(.loadInProgress), InvariantID.oneLoad.rawValue)
    }

    func testBannerAuthorizationFollowsEligibility() {
        var state = AdServingState()
        XCTAssertNil(state.bannerAuthorization(for: banner), InvariantID.offNoServe.rawValue)
        state.enable(policy(environment: .test, tracking: .disabled, consent: .assumedGranted, frequency: .unlimited))
        XCTAssertNil(state.bannerAuthorization(for: banner), InvariantID.consentBeforeRequest.rawValue)
        driveToReady(&state)
        XCTAssertEqual(
            state.bannerAuthorization(for: banner)?.adUnitID,
            GoogleDemoAdUnit.id(for: .banner),
        )
        state.updateEntitlement(.adFree)
        XCTAssertNil(state.bannerAuthorization(for: banner), InvariantID.adFreeNoInventory.rawValue)
    }

    private func permitLoad(_ state: inout AdServingState) -> LoadAuthorization? {
        guard case .permit(let authorization) = state.requestLoad(fullscreen) else { return nil }
        return authorization
    }

    private func completeShow(_ state: inout AdServingState) {
        guard let authorization = permitLoad(&state) else {
            XCTFail("expected a load")
            return
        }
        state.applyLoadResult(slot: fullscreen, generation: authorization.generation, result: .loaded)
        guard case .permit(let present) = state.requestPresent(fullscreen) else {
            XCTFail("expected a presentation")
            return
        }
        state.applyPresentResult(slot: fullscreen, generation: present.generation, result: .completed)
    }

    private func driveToReady(
        _ state: inout AdServingState,
        observation: DistributionObservation = .unknown,
    ) {
        for _ in 0..<8 {
            switch state.beginPrepare() {
            case .none, .ready, .blocked:
                return
            case .gatherConsent(let generation):
                state.applyConsent(.allowed(privacyOptionsRequired: false), generation: generation)
            case .requestTracking:
                state.finishTrackingRequest()
            case .resolveEnvironment:
                state.applyDistribution(observation)
            case .startSDK:
                state.applySDKStart(.started)
            }
        }
    }

    private func policy(
        environment: AdEnvironmentPolicy,
        tracking: AdTrackingAuthorizationPolicy = .requestAfterConsent,
        consent: ConsentRequirement = .required,
        frequency: FrequencyPolicy,
    ) -> EnabledAdPolicy {
        EnabledAdPolicy(
            adUnits: [
                fullscreen: AdUnitConfiguration(format: .interstitial, productionAdUnitID: "ca-app-pub-example/fullscreen"),
                banner: AdUnitConfiguration(format: .banner, productionAdUnitID: "ca-app-pub-example/banner"),
            ],
            environmentPolicy: environment,
            trackingAuthorizationPolicy: tracking,
            consentRequirement: consent,
            frequency: frequency,
        )
    }
}
