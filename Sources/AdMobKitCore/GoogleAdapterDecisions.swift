import Foundation

/// Decisions `GoogleAdNetwork` applies around the Google SDK.
///
/// Nothing here imports Google Mobile Ads, so the checks run on Linux.
package enum GoogleAdapterDecisions {
    /// `start()` is always preceded by disabling mediation-adapter initialization.
    /// Partner SDKs are not started by this package.
    package static let disablesMediationInitialization = true

    package static func consentFormResult(
        canRequestAds: Bool,
        privacyOptionsRequired: Bool,
    ) -> ConsentFormResult {
        if canRequestAds {
            return .allowed(privacyOptionsRequired: privacyOptionsRequired)
        }
        return .denied(privacyOptionsRequired: privacyOptionsRequired)
    }

    package static func privacyOptionsResult(
        canRequestAds: Bool,
        privacyOptionsRequired: Bool,
    ) -> PrivacyOptionsResult {
        if canRequestAds {
            return .stillAllowed(privacyOptionsRequired: privacyOptionsRequired)
        }
        return .denied(privacyOptionsRequired: privacyOptionsRequired)
    }

    /// Banner inventory is a view, not a fullscreen load.
    package enum FullScreenLoad: Equatable, Sendable {
        case notRequested
        case interstitial
        case rewarded
        case rewardedInterstitial
    }

    package static func fullScreenLoad(for format: AdFormat) -> FullScreenLoad {
        switch format {
        case .banner:
            .notRequested
        case .interstitial:
            .interstitial
        case .rewarded:
            .rewarded
        case .rewardedInterstitial:
            .rewardedInterstitial
        }
    }

    package static func dismissedFullScreen(impressionRecorded: Bool) -> PresentResult {
        impressionRecorded ? .completed : .dismissed
    }

    /// A recorded reward replaces the dismiss outcome. A failure with no reward stays a failure.
    package static func presentResult(outcome: PresentResult, rewardAmount: Int?) -> PresentResult {
        if let rewardAmount {
            return .rewarded(amount: rewardAmount)
        }
        return outcome
    }
}

/// The slice of Google Mobile Ads startup this package actually calls.
@MainActor
package protocol GoogleMobileAdsStarting: AnyObject {
    func disableMediationInitialization()
    func start() async
}

package enum GoogleSDKStartup {
    @MainActor
    package static func start(_ sdk: any GoogleMobileAdsStarting) async -> SDKStartResult {
        if GoogleAdapterDecisions.disablesMediationInitialization {
            sdk.disableMediationInitialization()
        }
        await sdk.start()
        return .started
    }
}

/// Fullscreen loads only. A banner must not reach these methods.
@MainActor
package protocol GoogleFullScreenLoading: AnyObject {
    func loadInterstitial(slot: AdSlot, adUnitID: String) async throws
    func loadRewarded(slot: AdSlot, adUnitID: String) async throws
    func loadRewardedInterstitial(slot: AdSlot, adUnitID: String) async throws
}

package enum GoogleLoadDispatch {
    @MainActor
    package static func load(
        slot: AdSlot,
        format: AdFormat,
        adUnitID: String,
        client: any GoogleFullScreenLoading,
    ) async -> LoadResult {
        do {
            switch GoogleAdapterDecisions.fullScreenLoad(for: format) {
            case .notRequested:
                return .failed
            case .interstitial:
                try await client.loadInterstitial(slot: slot, adUnitID: adUnitID)
            case .rewarded:
                try await client.loadRewarded(slot: slot, adUnitID: adUnitID)
            case .rewardedInterstitial:
                try await client.loadRewardedInterstitial(slot: slot, adUnitID: adUnitID)
            }
            return .loaded
        } catch {
            return .failed
        }
    }
}
