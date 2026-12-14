import Foundation

/// Pure decision state for one ad session.
///
/// The rules that must keep holding are written in `specs/AdServing.tla` and checked by the core tests.
/// This value does not call an ad SDK. The session asks it for a directive, then performs at most that one
/// network call, then feeds the observation back in.
struct AdServingState: Equatable, Hashable, Sendable {
    private(set) var entitlement: AdEntitlement = .standard
    private(set) var enabled: EnabledAdPolicy?
    private(set) var consent: ConsentPhase = .notApplicable
    private(set) var formDone = false
    private(set) var everAllowed = false
    private(set) var trackingRequested = false
    private(set) var sdkStarted = false
    private(set) var environment: ServingEnvironment?
    private(set) var privacyOptionsRequired = false
    private(set) var slots: [AdSlot: SlotRuntime] = [:]
    private(set) var policyEpoch: UInt64 = 0
    /// Monotonic so a dropped load cannot be completed by a callback that still carries the old number.
    private(set) var generationClock: UInt64 = 0
    private(set) var gatheringGeneration: UInt64 = 0
    private(set) var activeGatheringGeneration: UInt64?
    private(set) var trackingInFlight = false
    private(set) var environmentResolveInFlight = false
    private(set) var sdkStartInFlight = false
    private(set) var consentBlockedUntilNextPrepare = false
    private(set) var environmentBlockedUntilNextPrepare = false
    private(set) var sdkBlockedUntilNextPrepare = false

    var isOff: Bool { enabled == nil }

    var isEligible: Bool {
        enabled != nil
            && entitlement == .standard
            && consent == .allowed
            && sdkStarted
            && environment != nil
    }

    var trackingSettled: Bool {
        guard let enabled else { return true }
        switch enabled.trackingAuthorizationPolicy {
        case .disabled:
            return true
        case .requestAfterConsent:
            return trackingRequested
        }
    }

    var servingStatus: ServingStatus {
        guard enabled != nil else { return .off }
        if entitlement == .adFree { return .adFree }
        switch consent {
        case .notApplicable:
            return .off
        case .denied:
            return .denied
        case .unresolved, .gathering:
            return .preparing
        case .allowed:
            return isEligible ? .ready : .preparing
        }
    }

    mutating func enable(_ policy: EnabledAdPolicy) {
        policyEpoch += 1
        enabled = policy
        environment = nil
        trackingRequested = false
        privacyOptionsRequired = false
        clearInFlightFlags()
        switch policy.consentRequirement {
        case .assumedGranted:
            consent = .allowed
            formDone = true
            everAllowed = true
        case .required:
            consent = .unresolved
            formDone = false
        }
        var next: [AdSlot: SlotRuntime] = [:]
        for slot in policy.adUnits.keys {
            next[slot] = reset(slots[slot] ?? SlotRuntime(), clearShows: true)
        }
        for (slot, runtime) in slots where runtime.phase == .presenting && next[slot] == nil {
            var kept = runtime
            kept.shows = 0
            next[slot] = kept
        }
        slots = next
    }

    mutating func disable() {
        enabled = nil
        consent = .notApplicable
        formDone = false
        trackingRequested = false
        environment = nil
        privacyOptionsRequired = false
        clearInFlightFlags()
        var kept: [AdSlot: SlotRuntime] = [:]
        for (slot, runtime) in slots {
            let resetRuntime = reset(runtime, clearShows: false)
            if resetRuntime.phase == .presenting {
                kept[slot] = resetRuntime
            }
        }
        slots = kept
    }

    mutating func updateEntitlement(_ entitlement: AdEntitlement) {
        self.entitlement = entitlement
        if entitlement == .adFree {
            dropAllInventory()
        }
    }

    mutating func notePrepareEntered() {
        consentBlockedUntilNextPrepare = false
        environmentBlockedUntilNextPrepare = false
        sdkBlockedUntilNextPrepare = false
    }

    mutating func beginPrepare() -> PrepareDirective {
        guard let policy = enabled else { return .none }
        guard entitlement == .standard else { return .none }

        if consent == .unresolved {
            if consentBlockedUntilNextPrepare { return .blocked(.consentUnresolved) }
            consent = .gathering
            gatheringGeneration += 1
            activeGatheringGeneration = gatheringGeneration
            return .gatherConsent(generation: gatheringGeneration)
        }
        if consent == .gathering || consent == .notApplicable {
            return .none
        }

        if policy.trackingAuthorizationPolicy == .requestAfterConsent {
            if trackingInFlight { return .none }
            if !trackingRequested {
                guard formDone else { return .none }
                trackingInFlight = true
                return .requestTracking
            }
        }

        if consent == .denied {
            return .blocked(.consentDenied)
        }

        if environmentResolveInFlight { return .none }
        if environment == nil {
            if environmentBlockedUntilNextPrepare { return .blocked(.notReady) }
            if policy.environmentPolicy == .test {
                environment = .test
            } else {
                guard trackingSettled else { return .none }
                environmentResolveInFlight = true
                return .resolveEnvironment
            }
        }

        if sdkStartInFlight { return .none }
        if !sdkStarted {
            if sdkBlockedUntilNextPrepare { return .blocked(.notReady) }
            guard formDone, everAllowed, trackingSettled, environment != nil else { return .none }
            sdkStartInFlight = true
            return .startSDK
        }
        return .ready
    }

    mutating func applyConsent(_ result: ConsentFormResult, generation: UInt64) {
        guard consent == .gathering, activeGatheringGeneration == generation else { return }
        activeGatheringGeneration = nil
        switch result {
        case .allowed(let privacyOptionsRequired):
            consent = .allowed
            formDone = true
            everAllowed = true
            self.privacyOptionsRequired = privacyOptionsRequired
        case .denied(let privacyOptionsRequired):
            consent = .denied
            formDone = true
            self.privacyOptionsRequired = privacyOptionsRequired
        case .failed:
            consent = .unresolved
            formDone = false
            consentBlockedUntilNextPrepare = true
            privacyOptionsRequired = false
        }
    }

    mutating func cancelGathering(generation: UInt64) {
        guard consent == .gathering, activeGatheringGeneration == generation else { return }
        activeGatheringGeneration = nil
        consent = .unresolved
        formDone = false
        consentBlockedUntilNextPrepare = true
    }

    mutating func finishTrackingRequest() {
        guard trackingInFlight else { return }
        trackingInFlight = false
        trackingRequested = true
    }

    mutating func applyDistribution(_ observation: DistributionObservation) {
        let wasInFlight = environmentResolveInFlight
        environmentResolveInFlight = false
        guard wasInFlight, let policy = enabled else { return }
        guard entitlement == .standard, consent == .allowed, formDone, everAllowed, trackingSettled,
              environment == nil
        else {
            environmentBlockedUntilNextPrepare = true
            return
        }
        environment = AdUnitResolution.resolveServingEnvironment(
            policy: policy.environmentPolicy,
            observation: observation,
        )
    }

    mutating func applySDKStart(_ result: SDKStartResult) {
        let wasInFlight = sdkStartInFlight
        sdkStartInFlight = false
        guard wasInFlight else { return }
        switch result {
        case .failed:
            sdkBlockedUntilNextPrepare = true
        case .started:
            guard enabled != nil, entitlement == .standard, consent == .allowed, formDone, everAllowed,
                  trackingSettled, environment != nil
            else {
                sdkBlockedUntilNextPrepare = true
                return
            }
            sdkStarted = true
        }
    }

    mutating func requestLoad(_ slot: AdSlot) -> LoadDecision {
        guard enabled != nil else { return .deny(.adsOff) }
        guard entitlement == .standard else { return .deny(.adFree) }
        guard let unit = enabled?.adUnits[slot] else { return .deny(.unknownSlot) }
        switch consent {
        case .allowed:
            break
        case .denied:
            return .deny(.consentDenied)
        case .notApplicable:
            return .deny(.adsOff)
        case .unresolved, .gathering:
            return .deny(.consentUnresolved)
        }
        guard sdkStarted, let environment else { return .deny(.notReady) }
        guard unit.format != .banner else { return .deny(.invalidConfiguration) }
        guard var runtime = slots[slot] else { return .deny(.unknownSlot) }
        switch runtime.phase {
        case .loading:
            return .deny(.loadInProgress)
        case .loaded:
            return .deny(.alreadyLoaded)
        case .presenting:
            return .deny(.alreadyPresenting)
        case .idle:
            break
        }
        guard capAllowsAnotherShow(runtime.shows) else { return .deny(.frequencyCapReached) }
        guard let adUnitID = AdUnitResolution.resolvedAdUnitID(configuration: unit, environment: environment) else {
            return .deny(.invalidConfiguration)
        }
        generationClock += 1
        runtime.phase = .loading
        runtime.loadGeneration = generationClock
        slots[slot] = runtime
        return .permit(
            LoadAuthorization(
                slot: slot,
                format: unit.format,
                adUnitID: adUnitID,
                generation: generationClock,
            ),
        )
    }

    /// Returns whether the slot is now holding a loaded ad.
    @discardableResult
    mutating func applyLoadResult(slot: AdSlot, generation: UInt64, result: LoadResult) -> Bool {
        guard var runtime = slots[slot] else { return false }
        guard runtime.phase == .loading, runtime.loadGeneration == generation else { return false }
        runtime.loadGeneration = nil
        switch result {
        case .failed:
            runtime.phase = .idle
            slots[slot] = runtime
            return false
        case .loaded:
            if isEligible {
                runtime.phase = .loaded
                slots[slot] = runtime
                return true
            }
            generationClock += 1
            runtime.phase = .idle
            slots[slot] = runtime
            return false
        }
    }

    mutating func requestPresent(_ slot: AdSlot) -> PresentDecision {
        guard enabled != nil else { return .deny(.adsOff) }
        guard entitlement == .standard else {
            dropInventory(slot)
            return .deny(.adFree)
        }
        switch consent {
        case .allowed:
            break
        case .denied:
            dropInventory(slot)
            return .deny(.consentDenied)
        case .notApplicable:
            dropInventory(slot)
            return .deny(.adsOff)
        case .unresolved, .gathering:
            dropInventory(slot)
            return .deny(.consentUnresolved)
        }
        guard isEligible else { return .deny(.notReady) }
        guard let unit = enabled?.adUnits[slot] else { return .deny(.unknownSlot) }
        guard var runtime = slots[slot] else { return .deny(.unknownSlot) }
        switch runtime.phase {
        case .idle:
            return .deny(.noInventory)
        case .loading:
            return .deny(.loadInProgress)
        case .presenting:
            return .deny(.alreadyPresenting)
        case .loaded:
            break
        }
        guard capAllowsAnotherShow(runtime.shows) else { return .deny(.frequencyCapReached) }
        runtime.phase = .presenting
        runtime.presentEpoch = policyEpoch
        slots[slot] = runtime
        return .permit(
            PresentAuthorization(slot: slot, format: unit.format, generation: policyEpoch),
        )
    }

    mutating func applyPresentResult(slot: AdSlot, generation: UInt64, result: PresentResult) {
        guard var runtime = slots[slot] else { return }
        guard runtime.phase == .presenting, runtime.presentEpoch == generation else { return }
        let countsTowardCap = enabled != nil && runtime.presentEpoch == policyEpoch
        runtime.phase = .idle
        runtime.presentEpoch = 0
        if countsTowardCap {
            switch result {
            case .failed:
                break
            case .completed, .dismissed, .rewarded:
                runtime.shows += 1
            }
        }
        slots[slot] = runtime
    }

    func mayPresentPrivacyOptions() -> Bool {
        enabled != nil && privacyOptionsRequired && formDone && consent != .notApplicable
    }

    mutating func applyPrivacyOptions(_ result: PrivacyOptionsResult) {
        guard enabled != nil else { return }
        switch result {
        case .stillAllowed(let required):
            privacyOptionsRequired = required
        case .denied(let required):
            consent = .denied
            formDone = true
            privacyOptionsRequired = required
            dropAllInventory()
        case .failed:
            break
        }
    }

    func bannerAuthorization(for slot: AdSlot) -> BannerAuthorization? {
        guard isEligible, let environment, let unit = enabled?.adUnits[slot], unit.format == .banner else {
            return nil
        }
        guard let adUnitID = AdUnitResolution.resolvedAdUnitID(configuration: unit, environment: environment) else {
            return nil
        }
        return BannerAuthorization(slot: slot, adUnitID: adUnitID, generation: generationClock)
    }

    private mutating func dropAllInventory() {
        for slot in Array(slots.keys) {
            dropInventory(slot)
        }
    }

    private mutating func dropInventory(_ slot: AdSlot) {
        guard let runtime = slots[slot] else { return }
        slots[slot] = reset(runtime, clearShows: false)
    }

    private mutating func reset(_ runtime: SlotRuntime, clearShows: Bool) -> SlotRuntime {
        var runtime = runtime
        switch runtime.phase {
        case .loading:
            generationClock += 1
            runtime.phase = .idle
            runtime.loadGeneration = nil
        case .loaded:
            runtime.phase = .idle
            runtime.loadGeneration = nil
        case .idle, .presenting:
            break
        }
        if clearShows {
            runtime.shows = 0
        }
        return runtime
    }

    private mutating func clearInFlightFlags() {
        activeGatheringGeneration = nil
        trackingInFlight = false
        environmentResolveInFlight = false
        sdkStartInFlight = false
        consentBlockedUntilNextPrepare = false
        environmentBlockedUntilNextPrepare = false
        sdkBlockedUntilNextPrepare = false
    }

    private func capAllowsAnotherShow(_ shows: Int) -> Bool {
        guard let enabled else { return false }
        guard let limit = FrequencyPolicy.limit(enabled.frequency) else { return true }
        return shows < limit
    }
}

enum ConsentPhase: Equatable, Hashable, Sendable {
    case notApplicable
    case unresolved
    case gathering
    case allowed
    case denied
}

enum SlotPhase: Equatable, Hashable, Sendable {
    case idle
    case loading
    case loaded
    case presenting
}

struct SlotRuntime: Equatable, Hashable, Sendable {
    var phase: SlotPhase = .idle
    var loadGeneration: UInt64?
    var presentEpoch: UInt64 = 0
    var shows = 0
}

enum PrepareDirective: Equatable, Sendable {
    case none
    case gatherConsent(generation: UInt64)
    case requestTracking
    case resolveEnvironment
    case startSDK
    case ready
    case blocked(NotServedReason)
}

enum LoadDecision: Equatable, Sendable {
    case deny(NotServedReason)
    case permit(LoadAuthorization)
}

enum PresentDecision: Equatable, Sendable {
    case deny(NotServedReason)
    case permit(PresentAuthorization)
}
