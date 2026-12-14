import Foundation

/// Ad network used by UI tests. It does not reference Google Mobile Ads.
///
/// Interactive presentation shows a plain screen where UIKit exists, and otherwise
/// finishes immediately. Neither path uses a timer.
@MainActor
public final class StandInAdNetwork: AdNetworkPort {
    public let script: StandInScript
    private let armed: Bool
    private var loadedUnitIDs: [AdSlot: String] = [:]
    private(set) var loadAttempts = 0
    private(set) var presentAttempts = 0

    /// `armed` is forced off in a release build, even if the caller passes true.
    public init(script: StandInScript = .interactive, armed: Bool? = nil) {
        self.script = script
        let requested = armed ?? StandInLaunchConfiguration.isArmed()
        self.armed = StandInLaunchConfiguration.debugBuild && requested
    }

    public func gatherConsentForm() async -> ConsentFormResult {
        guard armed else { return .failed }
        return script.consent
    }

    public func requestTrackingAuthorization() async {}

    public func observeDistribution() async -> DistributionObservation {
        StandInGuard.distributionObservation()
    }

    public func startSDK() async -> SDKStartResult {
        armed ? .started : .failed
    }

    public func requestLoad(_ authorization: LoadAuthorization) async -> LoadResult {
        loadAttempts += 1
        guard allows(authorization.adUnitID) else { return .failed }
        guard case .loaded = script.load else { return .failed }
        loadedUnitIDs[authorization.slot] = authorization.adUnitID
        return .loaded
    }

    public func requestPresent(_ authorization: PresentAuthorization) async -> PresentResult {
        presentAttempts += 1
        guard let adUnitID = loadedUnitIDs.removeValue(forKey: authorization.slot), allows(adUnitID) else {
            return .failed
        }
        switch script.present {
        case .failImmediately:
            return .failed
        case .dismissWithoutUI:
            return StandInFullscreen.finishedWithoutUI(format: authorization.format, rewardAmount: script.rewardAmount)
        case .interactive:
            return await StandInFullscreen.present(
                slot: authorization.slot,
                format: authorization.format,
                rewardAmount: script.rewardAmount,
            )
        }
    }

    public func presentPrivacyOptions() async -> PrivacyOptionsResult {
        .stillAllowed(privacyOptionsRequired: false)
    }

    private func allows(_ adUnitID: String) -> Bool {
        StandInGuard.allowsStandInUI(
            debugBuild: StandInLaunchConfiguration.debugBuild,
            armed: armed,
            adUnitID: adUnitID,
        )
    }
}

enum StandInSurfaces {
    @MainActor static var showsBanner = false
}

/// Composition-root switch. Feature screens keep using `AdSession` and `AdSlotBanner`.
public enum AdComposition {
    /// Enables the stand-in when this debug process was launched with the UI-test flag.
    /// A release build and a launch without the flag leave the session unchanged.
    @MainActor
    @discardableResult
    public static func useStandIn(
        on session: AdSession,
        policy: EnabledAdPolicy,
        script: StandInScript? = nil,
    ) -> Bool {
        guard StandInLaunchConfiguration.isArmed() else { return false }
        let network = StandInAdNetwork(script: script ?? StandInLaunchConfiguration.script(), armed: true)
        session.enable(policy, network: network)
        StandInSurfaces.showsBanner = true
        return true
    }
}

enum StandInFullscreen {
    static func finishedWithoutUI(format: AdFormat, rewardAmount: Int) -> PresentResult {
        if format == .rewarded || format == .rewardedInterstitial {
            return .rewarded(amount: rewardAmount)
        }
        return .dismissed
    }

    @MainActor
    static func present(slot: AdSlot, format: AdFormat, rewardAmount: Int) async -> PresentResult {
        #if canImport(UIKit)
        await StandInFullscreenController.present(slot: slot, format: format, rewardAmount: rewardAmount)
        #else
        return finishedWithoutUI(format: format, rewardAmount: rewardAmount)
        #endif
    }
}

#if canImport(UIKit)
import UIKit

@MainActor
final class StandInFullscreenController: UIViewController {
    private let format: AdFormat
    private let rewardAmount: Int
    private var continuation: CheckedContinuation<PresentResult, Never>?
    private var didFinish = false

    static func present(slot: AdSlot, format: AdFormat, rewardAmount: Int) async -> PresentResult {
        guard let host = StandInHost.topViewController() else { return .failed }
        let controller = StandInFullscreenController(format: format, rewardAmount: rewardAmount)
        controller.modalPresentationStyle = .fullScreen
        controller.view.accessibilityIdentifier = StandInAccessibility.fullscreen
        controller.view.accessibilityLabel = slot.rawValue
        return await withCheckedContinuation { continuation in
            controller.continuation = continuation
            host.present(controller, animated: false)
        }
    }

    init(format: AdFormat, rewardAmount: Int) {
        self.format = format
        self.rewardAmount = rewardAmount
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.alignment = .fill
        if format == .rewarded || format == .rewardedInterstitial {
            stack.addArrangedSubview(button(title: "Earn reward", identifier: StandInAccessibility.earnReward) { [weak self] in
                self?.finish(.rewarded(amount: self?.rewardAmount ?? 0))
            })
        }
        stack.addArrangedSubview(button(title: "Close", identifier: StandInAccessibility.close) { [weak self] in
            self?.finish(.dismissed)
        })
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
    }

    private func button(title: String, identifier: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .title2)
        button.accessibilityIdentifier = identifier
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func finish(_ result: PresentResult) {
        guard !didFinish else { return }
        didFinish = true
        dismiss(animated: false) { [continuation] in
            continuation?.resume(returning: result)
        }
        self.continuation = nil
    }
}

@MainActor
enum StandInHost {
    static func topViewController() -> UIViewController? {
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
#endif
