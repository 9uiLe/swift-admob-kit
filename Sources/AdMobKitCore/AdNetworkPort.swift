import Foundation

public enum ConsentFormResult: Equatable, Sendable {
    case allowed(privacyOptionsRequired: Bool)
    case denied(privacyOptionsRequired: Bool)
    case failed
}

public enum SDKStartResult: Equatable, Sendable {
    case started
    case failed
}

public enum LoadResult: Equatable, Sendable {
    case loaded
    case failed
}

public enum PresentResult: Equatable, Sendable {
    case completed
    case rewarded(amount: Int)
    case dismissed
    case failed
}

public enum PrivacyOptionsResult: Equatable, Sendable {
    case stillAllowed(privacyOptionsRequired: Bool)
    case denied(privacyOptionsRequired: Bool)
    case failed
}

/// The only gateway to a concrete ad SDK.
///
/// Methods that load or show take an authorization minted by the decision state.
/// `NoAdNetwork` is the backstop used while ads are off; a correct session does not call it.
@MainActor
public protocol AdNetworkPort: AnyObject {
    func gatherConsentForm() async -> ConsentFormResult
    func requestTrackingAuthorization() async
    func observeDistribution() async -> DistributionObservation
    func startSDK() async -> SDKStartResult
    func requestLoad(_ authorization: LoadAuthorization) async -> LoadResult
    func requestPresent(_ authorization: PresentAuthorization) async -> PresentResult
    func presentPrivacyOptions() async -> PrivacyOptionsResult
}

/// Network stand-in that records nothing and starts nothing.
/// Used when the app has not supplied an SDK adapter.
@MainActor
public final class NoAdNetwork: AdNetworkPort {
    public init() {}

    public func gatherConsentForm() async -> ConsentFormResult { .failed }
    public func requestTrackingAuthorization() async {}
    public func observeDistribution() async -> DistributionObservation { .unknown }
    public func startSDK() async -> SDKStartResult { .failed }
    public func requestLoad(_ authorization: LoadAuthorization) async -> LoadResult { .failed }
    public func requestPresent(_ authorization: PresentAuthorization) async -> PresentResult { .failed }
    public func presentPrivacyOptions() async -> PrivacyOptionsResult { .failed }
}
