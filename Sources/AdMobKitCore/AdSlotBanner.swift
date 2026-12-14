import Foundation

enum AdSlotBannerAvailability {
    static var isLinked: Bool {
        #if canImport(SwiftUI)
        true
        #else
        false
        #endif
    }
}

#if canImport(SwiftUI)
import SwiftUI

enum BannerRenderer {
    @MainActor static var google: (@MainActor (BannerAuthorization, CGFloat) -> AnyView)?
}

public enum AdSlotBannerRenderer {
    @MainActor
    public static func install(
        _ render: @escaping @MainActor (BannerAuthorization, CGFloat) -> AnyView,
    ) {
        BannerRenderer.google = render
    }
}

/// Banner the feature screens use. It does not import Google Mobile Ads.
///
/// The composition root either arms the stand-in or installs the Google renderer.
/// With neither, and whenever the session refuses a banner, this view is empty.
public struct AdSlotBanner: View {
    private let slot: AdSlot
    private let session: AdSession
    private let maximumHeight: CGFloat

    @MainActor
    public init(slot: AdSlot, session: AdSession, maximumHeight: CGFloat) {
        self.slot = slot
        self.session = session
        self.maximumHeight = maximumHeight
    }

    public var body: some View {
        Group {
            if let authorization = session.bannerAuthorization(for: slot),
               StandInSurfaces.showsBanner,
               StandInGuard.allowsStandInUI(
                   debugBuild: StandInLaunchConfiguration.debugBuild,
                   armed: true,
                   adUnitID: authorization.adUnitID,
               ) {
                StandInBannerBody(maximumHeight: maximumHeight, slot: slot)
            } else if let authorization = session.bannerAuthorization(for: slot),
                      let google = BannerRenderer.google {
                google(authorization, maximumHeight)
            } else {
                Color.clear.frame(height: 0)
            }
        }
    }
}

struct StandInBannerBody: View {
    let maximumHeight: CGFloat
    let slot: AdSlot

    var body: some View {
        ZStack {
            Color(white: 0.92)
            Text("Test ad")
                .foregroundStyle(.black)
        }
        .frame(maxWidth: .infinity)
        .frame(height: maximumHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(StandInAccessibility.banner)
        .accessibilityLabel(slot.rawValue)
    }
}

#endif
