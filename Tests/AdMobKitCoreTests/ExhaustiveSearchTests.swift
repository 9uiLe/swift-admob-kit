@testable import AdMobKitCore
import XCTest

final class ExhaustiveSearchTests: XCTestCase {
    func testEveryReachableStateKeepsTheDecisionRules() {
        let search = ExhaustiveSearch()
        let result = search.run()
        XCTAssertGreaterThan(result.visited, 10)
        XCTAssertEqual(
            result.violations,
            [],
            result.violations.joined(separator: "\n"),
        )
    }
}

private struct ExhaustiveSearch {
    let fullscreen = AdSlot(rawValue: "fullscreen")
    let banner = AdSlot(rawValue: "banner")
    let missing = AdSlot(rawValue: "missing")

    func run() -> (visited: Int, violations: [String]) {
        var queue = [AdServingState()]
        var seen: Set<AdServingState> = [AdServingState()]
        var violations: [String] = []
        var visited = 0
        while let state = queue.popLast() {
            visited += 1
            if violations.count > 12 { break }
            for action in actions(for: state) {
                var next = state
                let kind = action.apply(to: &next)
                violations.append(contentsOf: ExhaustiveRules.breaches(before: state, after: next, kind: kind))
                if !ExhaustiveRules.shouldEnqueue(next) { continue }
                if seen.insert(next).inserted {
                    queue.append(next)
                }
            }
        }
        return (visited, violations)
    }

    private func actions(for state: AdServingState) -> [ExploreAction] {
        let generation = state.activeGatheringGeneration ?? .max
        let loadGeneration = state.slots[fullscreen]?.loadGeneration ?? .max
        let presentEpoch = state.slots[fullscreen]?.presentEpoch ?? .max
        return [
            .disable,
            .enable(unlimitedPolicy),
            .enable(cappedPolicy),
            .entitlement(.adFree),
            .entitlement(.standard),
            .notePrepare,
            .beginPrepare,
            .consent(.allowed(privacyOptionsRequired: false), generation),
            .consent(.denied(privacyOptionsRequired: true), generation),
            .consent(.failed, generation),
            .finishTracking,
            .distribution(.unknown),
            .distribution(.production),
            .distribution(.xcode),
            .sdk(.started),
            .sdk(.failed),
            .load(fullscreen),
            .load(banner),
            .load(missing),
            .loadResult(fullscreen, loadGeneration, .loaded, stale: false),
            .loadResult(fullscreen, .max, .loaded, stale: true),
            .loadResult(fullscreen, loadGeneration, .failed, stale: false),
            .present(fullscreen),
            .present(missing),
            .presentResult(fullscreen, presentEpoch, .completed),
            .presentResult(fullscreen, presentEpoch, .failed),
            .privacy(.denied(privacyOptionsRequired: true)),
            .cancelGather(generation),
        ]
    }

    private var unlimitedPolicy: EnabledAdPolicy {
        EnabledAdPolicy(
            adUnits: [
                fullscreen: AdUnitConfiguration(format: .interstitial, productionAdUnitID: "ca-app-pub-example/fullscreen"),
                banner: AdUnitConfiguration(format: .banner, productionAdUnitID: "ca-app-pub-example/banner"),
            ],
            environmentPolicy: .automatic,
            trackingAuthorizationPolicy: .requestAfterConsent,
            consentRequirement: .required,
            frequency: .unlimited,
        )
    }

    private var cappedPolicy: EnabledAdPolicy {
        EnabledAdPolicy(
            adUnits: [
                fullscreen: AdUnitConfiguration(format: .interstitial, productionAdUnitID: "ca-app-pub-example/fullscreen"),
            ],
            environmentPolicy: .test,
            trackingAuthorizationPolicy: .disabled,
            consentRequirement: .assumedGranted,
            frequency: .atMostPerSession(1),
        )
    }
}

private enum ExploreAction {
    case disable
    case enable(EnabledAdPolicy)
    case entitlement(AdEntitlement)
    case notePrepare
    case beginPrepare
    case consent(ConsentFormResult, UInt64)
    case finishTracking
    case distribution(DistributionObservation)
    case sdk(SDKStartResult)
    case load(AdSlot)
    case loadResult(AdSlot, UInt64, LoadResult, stale: Bool)
    case present(AdSlot)
    case presentResult(AdSlot, UInt64, PresentResult)
    case privacy(PrivacyOptionsResult)
    case cancelGather(UInt64)

    func apply(to state: inout AdServingState) -> ExploreKind {
        switch self {
        case .disable:
            state.disable()
            return .other
        case .enable(let policy):
            state.enable(policy)
            return .other
        case .entitlement(let entitlement):
            state.updateEntitlement(entitlement)
            return .other
        case .notePrepare:
            state.notePrepareEntered()
            return .other
        case .beginPrepare:
            return .prepare(state.beginPrepare())
        case .consent(let result, let generation):
            state.applyConsent(result, generation: generation)
            return .other
        case .finishTracking:
            state.finishTrackingRequest()
            return .other
        case .distribution(let observation):
            state.applyDistribution(observation)
            return .other
        case .sdk(let result):
            state.applySDKStart(result)
            return .other
        case .load(let slot):
            return .load(slot, state.requestLoad(slot))
        case .loadResult(let slot, let generation, let result, let stale):
            let before = state.slots[slot]
            _ = state.applyLoadResult(slot: slot, generation: generation, result: result)
            return .loadResult(slot: slot, before: before, after: state.slots[slot], stale: stale)
        case .present(let slot):
            return .present(slot, state.requestPresent(slot))
        case .presentResult(let slot, let generation, let result):
            let showsBefore = state.slots[slot]?.shows ?? 0
            state.applyPresentResult(slot: slot, generation: generation, result: result)
            let showsAfter = state.slots[slot]?.shows ?? showsBefore
            return .presentResult(result: result, showsBefore: showsBefore, showsAfter: showsAfter)
        case .privacy(let result):
            state.applyPrivacyOptions(result)
            return .other
        case .cancelGather(let generation):
            state.cancelGathering(generation: generation)
            return .other
        }
    }
}

private enum ExploreKind {
    case other
    case prepare(PrepareDirective)
    case load(AdSlot, LoadDecision)
    case loadResult(slot: AdSlot, before: SlotRuntime?, after: SlotRuntime?, stale: Bool)
    case present(AdSlot, PresentDecision)
    case presentResult(result: PresentResult, showsBefore: Int, showsAfter: Int)
}

private enum ExhaustiveRules {
    static func shouldEnqueue(_ state: AdServingState) -> Bool {
        if state.policyEpoch > 3 || state.generationClock > 8 || state.gatheringGeneration > 4 {
            return false
        }
        return state.slots.values.allSatisfy { $0.shows <= 3 }
    }

    static func breaches(before: AdServingState, after: AdServingState, kind: ExploreKind) -> [String] {
    var found: [String] = []
    found.append(contentsOf: stateBreaches(after))
    switch kind {
    case .other:
        break
    case .prepare(let directive):
        if before.isOff, directive != .none {
            found.append(port(InvariantID.prepareOffIsNop))
            found.append(port(InvariantID.offNoServe))
        }
        if before.entitlement == .adFree, portName(directive) != nil {
            found.append(port(InvariantID.adFreeNoInventory))
        }
        if portName(directive) == "gatherConsentForm" {
            let legal = before.enabled?.consentRequirement == .required
                && before.entitlement == .standard
                && !before.isOff
                && before.consent == .unresolved
            if !legal { found.append(port(InvariantID.attAfterConsent)) }
        }
        if portName(directive) == "requestTrackingAuthorization" {
            let legal = before.formDone && before.entitlement == .standard && !before.isOff
                && (before.consent == .allowed || before.consent == .denied)
            if !legal { found.append(port(InvariantID.attAfterConsent)) }
        }
        if portName(directive) == "startSDK" {
            // Test-mode prepare resolves the environment in the same step that asks for SDK startup.
            let legal = !after.isOff && after.entitlement == .standard && after.consent == .allowed
                && after.formDone && after.everAllowed && after.trackingSettled
                && after.environment != nil && !after.sdkStarted
            if !legal { found.append(port(InvariantID.sdkAfterConsent)) }
        }
    case .load(_, let decision):
        if case .permit(let authorization) = decision {
            if !before.isEligible {
                found.append(port(InvariantID.consentBeforeRequest))
            }
            if before.environment == .test || before.environment == nil {
                if !authorization.adUnitID.hasPrefix("ca-app-pub-3940256099942544") {
                    found.append(port(InvariantID.unknownEnvironmentIsTest))
                }
            }
            if before.environment == .production {
                let hostID = before.enabled?.adUnits[authorization.slot]?.productionAdUnitID
                if authorization.adUnitID != hostID {
                    found.append(port(InvariantID.unknownEnvironmentIsTest))
                }
            }
            if before.slots[authorization.slot]?.phase == .loading {
                found.append(port(InvariantID.oneLoad))
            }
        }
    case .loadResult(_, let previous, let current, let stale):
        if stale, previous?.phase != current?.phase || previous?.shows != current?.shows {
            found.append(port(InvariantID.staleLoad))
        }
    case .present(_, let decision):
        if case .permit = decision, !before.isEligible {
            found.append(port(InvariantID.consentBeforeRequest))
        }
    case .presentResult(let result, let showsBefore, let showsAfter):
        if case .failed = result, showsBefore != showsAfter {
            found.append(port(InvariantID.failDoesNotSpendCap))
        }
    }
    return found
}

    static func stateBreaches(_ state: AdServingState) -> [String] {
    var found: [String] = []
    if state.isOff {
        if state.consent != .notApplicable || state.formDone || state.trackingRequested || state.environment != nil {
            found.append(port(InvariantID.offNoServe))
        }
    }
    if state.trackingRequested && !state.formDone {
        found.append(port(InvariantID.attAfterConsent))
    }
    if state.environment != nil && !state.trackingSettled {
        found.append(port(InvariantID.attAfterConsent))
    }
    if state.sdkStarted && !state.everAllowed {
        found.append(port(InvariantID.sdkAfterConsent))
    }
    for runtime in state.slots.values {
        if (runtime.phase == .loading || runtime.phase == .loaded) && !state.isEligible {
            found.append(port(InvariantID.consentBeforeRequest))
        }
        if state.isOff && (runtime.phase == .loading || runtime.phase == .loaded) {
            found.append(port(InvariantID.offNoServe))
        }
        if state.entitlement == .adFree && (runtime.phase == .loading || runtime.phase == .loaded) {
            found.append(port(InvariantID.adFreeNoInventory))
        }
        if (state.consent == .denied || state.consent == .notApplicable)
            && (runtime.phase == .loading || runtime.phase == .loaded) {
            found.append(port(InvariantID.revokeDropsInventory))
        }
        let live = runtime.phase == .loading
        if live != (runtime.loadGeneration != nil) {
            found.append(port(InvariantID.oneLoad))
            found.append(port(InvariantID.showOrder))
        }
        if (runtime.phase == .loaded || runtime.phase == .idle || runtime.phase == .presenting)
            && runtime.loadGeneration != nil {
            found.append(port(InvariantID.showOrder))
        }
        if let policy = state.enabled, let limit = FrequencyPolicy.limit(policy.frequency), runtime.shows > limit {
            found.append(port(InvariantID.frequency))
        }
    }
    return found
}

    static func port(_ id: InvariantID) -> String { id.rawValue }

    static func portName(_ directive: PrepareDirective) -> String? {
    switch directive {
    case .gatherConsent:
        "gatherConsentForm"
    case .requestTracking:
        "requestTrackingAuthorization"
    case .resolveEnvironment:
        "observeDistribution"
    case .startSDK:
        "startSDK"
    case .none, .ready, .blocked:
        nil
    }
    }
}
