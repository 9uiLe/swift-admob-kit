import AppTrackingTransparency
import Foundation
import StoreKit
import UIKit

// Google Mobile Ads is not Sendable and its delegate callbacks are nonisolated.
@preconcurrency import GoogleMobileAds
@preconcurrency import UserMessagingPlatform

/// Google Mobile Ads, UMP, and ATT adapter.
///
/// The session decides whether a call is allowed and passes an authorization.
/// This type performs that call and returns an observation. It does not choose
/// consent policy, frequency, or which unit id to use.
@MainActor
public final class GoogleAdNetwork: AdNetworkPort {
    fileprivate var interstitials: [AdSlot: InterstitialAd] = [:]
    fileprivate var rewarded: [AdSlot: RewardedAd] = [:]
    fileprivate var rewardedInterstitials: [AdSlot: RewardedInterstitialAd] = [:]

    public init() {}

    public func gatherConsentForm() async -> ConsentFormResult {
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            if let viewController = TopViewController.find() {
                try await ConsentForm.loadAndPresentIfRequired(from: viewController)
            }
        } catch {
            AdMobKitLog.logger.error(
                "failed to prepare consent flow: \(String(describing: error), privacy: .public)",
            )
            return .failed
        }
        return GoogleAdapterDecisions.consentFormResult(
            canRequestAds: ConsentInformation.shared.canRequestAds,
            privacyOptionsRequired: ConsentInformation.shared.privacyOptionsRequirementStatus == .required,
        )
    }

    public func requestTrackingAuthorization() async {
        _ = await ATTrackingManager.requestTrackingAuthorization()
    }

    public func observeDistribution() async -> DistributionObservation {
        for attempt in 1...3 {
            do {
                let result = try await AppTransaction.shared
                if let observation = observation(from: result) {
                    return observation
                }
            } catch {
                AdMobKitLog.logger.error(
                    "AppTransaction attempt \(attempt) failed: \(String(describing: error), privacy: .public)",
                )
                if attempt < 3 {
                    try? await Task.sleep(for: .milliseconds(300 * attempt))
                }
            }
        }
        if let observation = StoreDistribution.observation(
            receiptLastPathComponent: Bundle.main.appStoreReceiptURL?.lastPathComponent,
        ) {
            return observation
        }
        return .unknown
    }

    public func startSDK() async -> SDKStartResult {
        await GoogleSDKStartup.start(LiveGoogleSDK(owner: self))
    }

    public func requestLoad(_ authorization: LoadAuthorization) async -> LoadResult {
        let result = await GoogleLoadDispatch.load(
            slot: authorization.slot,
            format: authorization.format,
            adUnitID: authorization.adUnitID,
            client: LiveGoogleSDK(owner: self),
        )
        if result == .failed, GoogleAdapterDecisions.fullScreenLoad(for: authorization.format) != .notRequested {
            clear(authorization.slot, format: authorization.format)
        }
        return result
    }

    public func requestPresent(_ authorization: PresentAuthorization) async -> PresentResult {
        guard let viewController = TopViewController.find() else { return .failed }
        switch authorization.format {
        case .banner:
            return .failed
        case .interstitial:
            guard let ad = interstitials.removeValue(forKey: authorization.slot) else { return .failed }
            let events = FullScreenEvents()
            ad.fullScreenContentDelegate = events
            let outcome = await events.run { ad.present(from: viewController) }
            ad.fullScreenContentDelegate = nil
            return outcome
        case .rewarded:
            guard let ad = rewarded.removeValue(forKey: authorization.slot) else { return .failed }
            let events = FullScreenEvents()
            ad.fullScreenContentDelegate = events
            let reward = ad.adReward.amount.intValue
            let outcome = await events.run {
                ad.present(from: viewController) { events.recordReward(reward) }
            }
            ad.fullScreenContentDelegate = nil
            return events.rewardedResult(or: outcome)
        case .rewardedInterstitial:
            guard let ad = rewardedInterstitials.removeValue(forKey: authorization.slot) else { return .failed }
            let events = FullScreenEvents()
            ad.fullScreenContentDelegate = events
            let reward = ad.adReward.amount.intValue
            let outcome = await events.run {
                ad.present(from: viewController) { events.recordReward(reward) }
            }
            ad.fullScreenContentDelegate = nil
            return events.rewardedResult(or: outcome)
        }
    }

    public func presentPrivacyOptions() async -> PrivacyOptionsResult {
        guard let viewController = TopViewController.find() else { return .failed }
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: viewController)
        } catch {
            AdMobKitLog.logger.error(
                "failed to present privacy options form: \(String(describing: error), privacy: .public)",
            )
            return .failed
        }
        return GoogleAdapterDecisions.privacyOptionsResult(
            canRequestAds: ConsentInformation.shared.canRequestAds,
            privacyOptionsRequired: ConsentInformation.shared.privacyOptionsRequirementStatus == .required,
        )
    }

    private func clear(_ slot: AdSlot, format: AdMobKitCore.AdFormat) {
        switch format {
        case .banner:
            break
        case .interstitial:
            interstitials[slot] = nil
        case .rewarded:
            rewarded[slot] = nil
        case .rewardedInterstitial:
            rewardedInterstitials[slot] = nil
        }
    }

    /// Unit-id selection is not a purchase trust boundary. An unverified transaction's
    /// environment is still a distribution fact; an unreadable one becomes `.unknown`,
    /// which the core resolves to test ads.
    private func observation(from result: VerificationResult<AppTransaction>) -> DistributionObservation? {
        let transaction: AppTransaction
        switch result {
        case let .verified(value):
            transaction = value
        case let .unverified(value, error):
            AdMobKitLog.logger.error(
                "unverified AppTransaction; using environment anyway: \(String(describing: error), privacy: .public)",
            )
            transaction = value
        }
        return StoreDistribution.observation(for: transaction.environment)
    }
}

@MainActor
package final class LiveGoogleSDK: GoogleMobileAdsStarting, GoogleFullScreenLoading {
    unowned let owner: GoogleAdNetwork

    init(owner: GoogleAdNetwork) {
        self.owner = owner
    }

    package func disableMediationInitialization() {
        MobileAds.shared.disableMediationInitialization()
    }

    package func start() async {
        _ = await MobileAds.shared.start()
    }

    package func loadInterstitial(slot: AdSlot, adUnitID: String) async throws {
        do {
            owner.interstitials[slot] = try await InterstitialAd.load(with: adUnitID, request: Request())
        } catch {
            logLoadFailure(slot: slot, error: error)
            throw error
        }
    }

    package func loadRewarded(slot: AdSlot, adUnitID: String) async throws {
        do {
            owner.rewarded[slot] = try await RewardedAd.load(with: adUnitID, request: Request())
        } catch {
            logLoadFailure(slot: slot, error: error)
            throw error
        }
    }

    package func loadRewardedInterstitial(slot: AdSlot, adUnitID: String) async throws {
        do {
            owner.rewardedInterstitials[slot] = try await RewardedInterstitialAd.load(with: adUnitID, request: Request())
        } catch {
            logLoadFailure(slot: slot, error: error)
            throw error
        }
    }

    private func logLoadFailure(slot: AdSlot, error: Error) {
        AdMobKitLog.logger.error(
            "failed to load ad for slot=\(slot.rawValue, privacy: .public): \(String(describing: error), privacy: .public)",
        )
    }
}

@MainActor
enum TopViewController {
    static func find() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { scene in scene.windows }
        var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

@MainActor
private final class FullScreenEvents: NSObject, FullScreenContentDelegate {
    private var rewardAmount: Int?
    private var impressionRecorded = false
    private var continuation: CheckedContinuation<PresentResult, Never>?

    func recordReward(_ amount: Int) {
        rewardAmount = amount
    }

    func rewardedResult(or outcome: PresentResult) -> PresentResult {
        GoogleAdapterDecisions.presentResult(outcome: outcome, rewardAmount: rewardAmount)
    }

    func run(present: () -> Void) async -> PresentResult {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            present()
        }
    }

    nonisolated func adDidRecordImpression(_: FullScreenPresentingAd) {
        Task { @MainActor in
            self.impressionRecorded = true
        }
    }

    nonisolated func adDidDismissFullScreenContent(_: FullScreenPresentingAd) {
        Task { @MainActor in
            self.finish(with: GoogleAdapterDecisions.dismissedFullScreen(impressionRecorded: self.impressionRecorded))
        }
    }

    nonisolated func ad(
        _: FullScreenPresentingAd,
        didFailToPresentFullScreenContentWithError error: Error,
    ) {
        Task { @MainActor in
            AdMobKitLog.logger.error(
                "failed to present full-screen ad: \(String(describing: error), privacy: .public)",
            )
            self.finish(with: .failed)
        }
    }

    private func finish(with outcome: PresentResult) {
        continuation?.resume(returning: outcome)
        continuation = nil
    }
}
