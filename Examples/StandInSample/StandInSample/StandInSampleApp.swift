import AdMobKitCore
import SwiftUI

#if canImport(GoogleMobileAds)
import AdMobKit
#endif

@main
struct StandInSampleApp: App {
    var body: some Scene {
        WindowGroup {
            SampleScreen()
        }
    }
}
