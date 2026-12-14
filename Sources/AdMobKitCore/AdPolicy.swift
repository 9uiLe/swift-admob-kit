import Foundation

/// A host-defined key for one ad location. The kit does not attach screen or reward meaning to it.
public struct AdSlot: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public enum AdFormat: String, Codable, Equatable, Hashable, Sendable {
    case banner
    case interstitial
    case rewarded
    case rewardedInterstitial
}

/// Production unit id and format for one slot.
/// Demo unit ids are chosen inside the kit whenever the resolved environment is test.
public struct AdUnitConfiguration: Codable, Equatable, Hashable, Sendable {
    public let format: AdFormat
    public let productionAdUnitID: String

    public init(format: AdFormat, productionAdUnitID: String) {
        self.format = format
        self.productionAdUnitID = productionAdUnitID
    }
}

public enum AdEnvironmentPolicy: Codable, Equatable, Hashable, Sendable {
    /// DEBUG-equivalent signals are not consulted. Distribution observations choose the environment.
    /// Unknown observations use test ads. There is no force-production policy.
    case automatic
    /// Always use Google's public demo unit ids.
    case test
}

public enum AdTrackingAuthorizationPolicy: Codable, Equatable, Hashable, Sendable {
    /// Ask for App Tracking Transparency only after the consent form has finished or consent was assumed.
    case requestAfterConsent
    /// Do not ask for tracking authorization.
    case disabled
}

public enum ConsentRequirement: Codable, Equatable, Hashable, Sendable {
    /// Show the consent form and wait for its result before any ad request.
    case required
    /// The host asserts that consent is already settled. The kit does not present a consent form.
    case assumedGranted
}

public enum FrequencyPolicy: Codable, Equatable, Hashable, Sendable {
    /// Do not limit fullscreen presentations. This is not a hidden default cap.
    case unlimited
    /// Maximum number of successful fullscreen presentations per slot since the latest `enable`.
    /// A failed presentation does not consume one. Values below zero are treated as zero.
    case atMostPerSession(Int)
}

public enum AdEntitlement: Codable, Equatable, Hashable, Sendable {
    case standard
    case adFree
}

/// Policy used only while ads are switched on. The launch default is an `AdSession` that is off
/// and does not carry this value.
public struct EnabledAdPolicy: Codable, Equatable, Hashable, Sendable {
    public var adUnits: [AdSlot: AdUnitConfiguration]
    public var environmentPolicy: AdEnvironmentPolicy
    public var trackingAuthorizationPolicy: AdTrackingAuthorizationPolicy
    public var consentRequirement: ConsentRequirement
    public var frequency: FrequencyPolicy

    public init(
        adUnits: [AdSlot: AdUnitConfiguration],
        environmentPolicy: AdEnvironmentPolicy = .automatic,
        trackingAuthorizationPolicy: AdTrackingAuthorizationPolicy = .requestAfterConsent,
        consentRequirement: ConsentRequirement = .required,
        frequency: FrequencyPolicy = .unlimited,
    ) {
        self.adUnits = adUnits
        self.environmentPolicy = environmentPolicy
        self.trackingAuthorizationPolicy = trackingAuthorizationPolicy
        self.consentRequirement = consentRequirement
        self.frequency = frequency
    }
}

public enum NotServedReason: String, Codable, Equatable, Hashable, Sendable {
    case adsOff
    case adFree
    case consentUnresolved
    case consentDenied
    case notReady
    case unknownSlot
    case invalidConfiguration
    case loadInProgress
    case alreadyLoaded
    case alreadyPresenting
    case frequencyCapReached
    case loadFailed
    case presentationFailed
    case noInventory
    case adapterMissing
    case superseded
}

public enum AdLoadOutcome: Equatable, Sendable {
    case loaded
    case notServed(NotServedReason)
}

public enum AdPresentationOutcome: Equatable, Sendable {
    case completed
    case rewarded(amount: Int)
    case dismissed
    case notServed(NotServedReason)
}

/// What the host can rely on right now. Switch over this instead of combining booleans.
public enum ServingStatus: Equatable, Hashable, Sendable {
    /// Ads are switched off. No consent prompt, tracking prompt, or ad request will run.
    case off
    /// The person is ad-free. Cached ads are dropped and no new request will run.
    case adFree
    /// Ads are on, but consent, tracking, the environment, or SDK startup is not finished.
    case preparing
    /// Consent was denied. No ad request will run until a later `prepare()` gathers consent again.
    case denied
    /// A fullscreen load or a banner authorization may be issued, subject to frequency and slot state.
    case ready
}
