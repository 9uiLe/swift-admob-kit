import Foundation

/// Whether the test stand-in may show its own screens.
///
/// A release build cannot arm it. A production unit id cannot display it.
/// The stand-in reports an Xcode distribution observation, which resolves to test ads.
public enum StandInGuard {
    public static let demoPublisherPrefix = "ca-app-pub-3940256099942544/"

    public static func isDemoUnitID(_ adUnitID: String) -> Bool {
        adUnitID.hasPrefix(demoPublisherPrefix)
    }

    /// `INV-STAND-IN-NOT-IN-PRODUCTION`
    public static func allowsStandInUI(debugBuild: Bool, armed: Bool, adUnitID: String) -> Bool {
        debugBuild && armed && isDemoUnitID(adUnitID)
    }

    public static func distributionObservation() -> DistributionObservation {
        .xcode
    }
}

public enum StandInPresentMode: Equatable, Sendable {
    /// Show the stand-in screen and wait for its button. No timer.
    case interactive
    /// Finish without a screen. Used when no host view exists, including Linux.
    case dismissWithoutUI
    /// Return a presentation failure without showing a screen.
    case failImmediately
}

public struct StandInScript: Equatable, Sendable {
    public var load: LoadResult
    public var present: StandInPresentMode
    public var rewardAmount: Int
    public var consent: ConsentFormResult

    public init(
        load: LoadResult = .loaded,
        present: StandInPresentMode = .interactive,
        rewardAmount: Int = 1,
        consent: ConsentFormResult = .allowed(privacyOptionsRequired: false),
    ) {
        self.load = load
        self.present = present
        self.rewardAmount = rewardAmount
        self.consent = consent
    }

    public static let interactive = StandInScript()
}

/// Launch flags a UI test sets. Release builds ignore them.
public enum StandInLaunchConfiguration {
    public static let argument = "-AdMobKitStandIn"
    public static let environmentKey = "ADMOB_KIT_STAND_IN"
    public static let loadEnvironmentKey = "ADMOB_KIT_STAND_IN_LOAD"
    public static let presentEnvironmentKey = "ADMOB_KIT_STAND_IN_PRESENT"

    public static var debugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    public static func isArmed(
        arguments: [String],
        environment: [String: String],
        debugBuild: Bool,
    ) -> Bool {
        guard debugBuild else { return false }
        if environment[environmentKey] == "1" { return true }
        return arguments.contains(argument)
    }

    public static func isArmed() -> Bool {
        isArmed(
            arguments: ProcessInfo.processInfo.arguments,
            environment: ProcessInfo.processInfo.environment,
            debugBuild: debugBuild,
        )
    }

    public static func script(
        environment: [String: String] = ProcessInfo.processInfo.environment,
    ) -> StandInScript {
        var script = StandInScript.interactive
        if environment[loadEnvironmentKey] == "fail" {
            script.load = .failed
        }
        if environment[presentEnvironmentKey] == "fail" {
            script.present = .failImmediately
        }
        return script
    }
}

public enum StandInAccessibility {
    public static let banner = "AdMobKit.StandIn.Banner"
    public static let fullscreen = "AdMobKit.StandIn.Fullscreen"
    public static let close = "AdMobKit.StandIn.Close"
    public static let earnReward = "AdMobKit.StandIn.EarnReward"
}
