@testable import AdMobKitCore
import XCTest

@MainActor
final class StandInGuardTests: XCTestCase {
    private let slot = AdSlot(rawValue: "level-complete")

    func testReleaseBuildAndProductionIDsCannotShowStandInUI() {
        let demo = GoogleDemoAdUnit.id(for: .interstitial)
        let cases: [(Bool, Bool, String, Bool)] = [
            (false, true, demo, false),
            (true, false, demo, false),
            (true, true, "ca-app-pub-example/fullscreen", false),
            (true, true, demo, true),
        ]
        for (debugBuild, armed, adUnitID, expected) in cases {
            XCTAssertEqual(
                StandInGuard.allowsStandInUI(debugBuild: debugBuild, armed: armed, adUnitID: adUnitID),
                expected,
                InvariantID.standInNotInProduction.rawValue,
            )
        }
        XCTAssertFalse(
            StandInLaunchConfiguration.isArmed(
                arguments: [StandInLaunchConfiguration.argument],
                environment: [:],
                debugBuild: false,
            ),
        )
        XCTAssertFalse(
            StandInLaunchConfiguration.isArmed(arguments: [], environment: [:], debugBuild: true),
        )
        XCTAssertTrue(
            StandInLaunchConfiguration.isArmed(
                arguments: [StandInLaunchConfiguration.argument],
                environment: [:],
                debugBuild: true,
            ),
        )
        XCTAssertTrue(
            StandInLaunchConfiguration.isArmed(
                arguments: [],
                environment: [StandInLaunchConfiguration.environmentKey: "1"],
                debugBuild: true,
            ),
        )
    }

    func testStandInDistributionResolvesToTestAds() async {
        let network = StandInAdNetwork(armed: true)
        let observation = await network.observeDistribution()
        XCTAssertEqual(observation, .xcode, InvariantID.standInNotInProduction.rawValue)
        XCTAssertEqual(
            AdUnitResolution.resolveServingEnvironment(policy: .automatic, observation: observation),
            .test,
        )
    }

    func testProductionUnitIDDoesNotLoadOrPresent() async {
        let network = StandInAdNetwork(armed: true)
        let production = LoadAuthorization(
            slot: slot,
            format: .interstitial,
            adUnitID: "ca-app-pub-example/fullscreen",
            generation: 1,
        )
        let loaded = await network.requestLoad(production)
        XCTAssertEqual(loaded, .failed, InvariantID.standInNotInProduction.rawValue)
        let presented = await network.requestPresent(
            PresentAuthorization(slot: slot, format: .interstitial, generation: 1),
        )
        XCTAssertEqual(presented, .failed)
    }

    func testUnarmedStandInDoesNotEnableTheSession() {
        let session = AdSession()
        let enabled = AdComposition.useStandIn(on: session, policy: policy(frequency: .unlimited))
        XCTAssertFalse(enabled)
        XCTAssertEqual(session.servingStatus, .off, InvariantID.standInNotInProduction.rawValue)
    }

    func testSessionStillRefusesAdsWhenOff() async {
        let network = StandInAdNetwork(armed: true)
        let session = AdSession(network: network)
        let outcome = await session.load(slot)
        XCTAssertEqual(outcome, .notServed(.adsOff))
        XCTAssertEqual(network.loadAttempts, 0, InvariantID.offNoServe.rawValue)
    }

    func testInteractiveStandInObeysTheFrequencyCap() async {
        let network = StandInAdNetwork(script: StandInScript(present: .dismissWithoutUI), armed: true)
        let session = AdSession(policy: policy(frequency: .atMostPerSession(1)), network: network)
        await session.prepare()
        XCTAssertEqual(session.servingStatus, .ready)
        let loaded = await session.load(slot)
        XCTAssertEqual(loaded, .loaded)
        let presented = await session.present(slot)
        XCTAssertEqual(presented, .dismissed)
        let capped = await session.load(slot)
        XCTAssertEqual(capped, .notServed(.frequencyCapReached), InvariantID.frequency.rawValue)
        XCTAssertEqual(network.loadAttempts, 1)
    }

    func testConfiguredFailuresDoNotShowASuccessfulAd() async {
        let failingLoad = StandInAdNetwork(script: StandInScript(load: .failed), armed: true)
        let session = AdSession(policy: policy(frequency: .unlimited), network: failingLoad)
        await session.prepare()
        let failedLoad = await session.load(slot)
        XCTAssertEqual(failedLoad, .notServed(.loadFailed))

        let failingPresent = StandInAdNetwork(
            script: StandInScript(present: .failImmediately),
            armed: true,
        )
        let other = AdSession(policy: policy(frequency: .unlimited), network: failingPresent)
        await other.prepare()
        let loaded = await other.load(slot)
        XCTAssertEqual(loaded, .loaded)
        let presented = await other.present(slot)
        XCTAssertEqual(presented, .notServed(.presentationFailed))
    }

    func testLaunchEnvironmentSelectsFailureOutcomes() {
        let script = StandInLaunchConfiguration.script(environment: [
            StandInLaunchConfiguration.loadEnvironmentKey: "fail",
            StandInLaunchConfiguration.presentEnvironmentKey: "fail",
        ])
        XCTAssertEqual(script.load, .failed)
        XCTAssertEqual(script.present, .failImmediately)
    }

    private func policy(frequency: FrequencyPolicy) -> EnabledAdPolicy {
        EnabledAdPolicy(
            adUnits: [
                slot: AdUnitConfiguration(
                    format: .interstitial,
                    productionAdUnitID: "ca-app-pub-example/fullscreen",
                ),
            ],
            environmentPolicy: .test,
            trackingAuthorizationPolicy: .disabled,
            consentRequirement: .assumedGranted,
            frequency: frequency,
        )
    }
}
