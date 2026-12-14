import SwiftUI

/// Registers the Google banner with `AdSlotBanner`. Call this from the composition root
/// only on the path that is allowed to link Google Mobile Ads.
public enum GoogleAdInstaller {
    @MainActor
    public static func installBannerRenderer() {
        AdSlotBannerRenderer.install { authorization, maximumHeight in
            AnyView(GoogleBannerHost(authorization: authorization, maximumHeight: maximumHeight))
        }
    }
}

struct GoogleBannerHost: View {
    let authorization: BannerAuthorization
    let maximumHeight: CGFloat
    @State private var isLoaded = false
    @State private var loadedAdSize: CGSize?

    var body: some View {
        GeometryReader { proxy in
            AdMobBannerRepresentable(
                authorization: authorization,
                width: proxy.size.width,
                maximumHeight: maximumHeight,
                isLoaded: $isLoaded,
                loadedAdSize: $loadedAdSize,
            )
            .frame(
                width: loadedAdSize?.width ?? proxy.size.width,
                height: loadedAdSize?.height ?? proxy.size.height,
            )
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
        .frame(height: maximumHeight)
        .opacity(isLoaded ? 1 : 0)
    }
}
