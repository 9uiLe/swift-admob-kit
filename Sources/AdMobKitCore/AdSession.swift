import Foundation

/// Host-facing session. Decisions happen on `AdServingState` before any network call.
///
/// Create it with no adapter while the app is shipping without ads. Pass a network only from the
/// composition root that is allowed to link the SDK, and only when ads are switched on.
@MainActor
public final class AdSession {
    private var state = AdServingState()
    private var network: any AdNetworkPort
    private var prepareTask: Task<Void, Never>?

    public init(network: any AdNetworkPort = NoAdNetwork()) {
        self.network = network
    }

    public convenience init(policy: EnabledAdPolicy, network: any AdNetworkPort) {
        self.init(network: network)
        enable(policy)
    }

    public var servingStatus: ServingStatus { state.servingStatus }
    public var entitlement: AdEntitlement { state.entitlement }
    public var privacyOptionsRequired: Bool { state.mayPresentPrivacyOptions() }

    /// Switches ads on. Does not replace the network. Use the overload that takes a network
    /// when the SDK adapter is first introduced.
    public func enable(_ policy: EnabledAdPolicy) {
        state.enable(policy)
    }

    public func enable(_ policy: EnabledAdPolicy, network: any AdNetworkPort) {
        self.network = network
        state.enable(policy)
    }

    public func disable() {
        state.disable()
    }

    public func updateEntitlement(_ entitlement: AdEntitlement) {
        state.updateEntitlement(entitlement)
    }

    public func prepare() async {
        if let prepareTask {
            await prepareTask.value
            return
        }
        let task = Task { @MainActor in
            await self.runPrepare()
        }
        prepareTask = task
        await task.value
        prepareTask = nil
    }

    public func load(_ slot: AdSlot) async -> AdLoadOutcome {
        if state.enabled != nil, state.entitlement == .standard, !hasAdapter {
            return .notServed(.adapterMissing)
        }
        switch state.requestLoad(slot) {
        case .deny(let reason):
            return .notServed(reason)
        case .permit(let authorization):
            let result = await network.requestLoad(authorization)
            let accepted = state.applyLoadResult(
                slot: authorization.slot,
                generation: authorization.generation,
                result: result,
            )
            switch result {
            case .failed:
                return .notServed(.loadFailed)
            case .loaded:
                return accepted ? .loaded : .notServed(.superseded)
            }
        }
    }

    public func present(_ slot: AdSlot) async -> AdPresentationOutcome {
        if state.enabled != nil, state.entitlement == .standard, !hasAdapter {
            return .notServed(.adapterMissing)
        }
        switch state.requestPresent(slot) {
        case .deny(let reason):
            return .notServed(reason)
        case .permit(let authorization):
            let result = await network.requestPresent(authorization)
            state.applyPresentResult(
                slot: authorization.slot,
                generation: authorization.generation,
                result: result,
            )
            switch result {
            case .completed:
                return .completed
            case .rewarded(let amount):
                return .rewarded(amount: amount)
            case .dismissed:
                return .dismissed
            case .failed:
                return .notServed(.presentationFailed)
            }
        }
    }

    public func presentPrivacyOptions() async {
        guard state.mayPresentPrivacyOptions(), hasAdapter else { return }
        let result = await network.presentPrivacyOptions()
        state.applyPrivacyOptions(result)
    }

    public func bannerAuthorization(for slot: AdSlot) -> BannerAuthorization? {
        guard hasAdapter else { return nil }
        return state.bannerAuthorization(for: slot)
    }

    private var hasAdapter: Bool { !(network is NoAdNetwork) }

    private func runPrepare() async {
        state.notePrepareEntered()
        guard state.isOff || hasAdapter else { return }
        while !Task.isCancelled {
            switch state.beginPrepare() {
            case .none, .ready, .blocked:
                return
            case .gatherConsent(let generation):
                let result = await network.gatherConsentForm()
                if Task.isCancelled {
                    state.cancelGathering(generation: generation)
                    return
                }
                state.applyConsent(result, generation: generation)
            case .requestTracking:
                await network.requestTrackingAuthorization()
                state.finishTrackingRequest()
            case .resolveEnvironment:
                let observation = await network.observeDistribution()
                state.applyDistribution(observation)
            case .startSDK:
                let result = await network.startSDK()
                state.applySDKStart(result)
            }
        }
    }
}
