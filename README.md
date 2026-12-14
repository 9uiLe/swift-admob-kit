# Swift AdMob Kit

[![CI](https://github.com/9uiLe/swift-admob-kit/actions/workflows/ci.yml/badge.svg)](https://github.com/9uiLe/swift-admob-kit/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

`AdMobKit` decides when an ad may be requested or shown, then talks to Google Mobile Ads only if that decision says yes.

The core is a Swift 6, `MainActor` session with an explicit off switch. An app can ship the call sites now, with ads off, without linking the Google SDK and without consent prompts, tracking prompts, or ad requests. Turning ads on later is a change at the composition root: enable a policy and pass the Google adapter. Consent, App Tracking Transparency, an ad-free entitlement, and frequency caps are part of that decision, not comments around the SDK.

Design notes: [docs/DESIGN.md](docs/DESIGN.md). The same rules in everyday Japanese: [docs/specs-ja.md](docs/specs-ja.md).

## Requirements

- iOS 26 or later for the Google adapter
- Swift 6.3 or later
- Xcode 26 or later, when building the iOS adapter

The decision core (`AdMobKitCore`) builds and tests on Linux. It does not link Google Mobile Ads.

## Installation

Depend on `AdMobKitCore` while ads are off:

```swift
.package(url: "https://github.com/9uiLe/swift-admob-kit.git", from: "0.2.0"),
// product: AdMobKitCore
```

When ads ship, depend on `AdMobKit` instead. That product re-exports the core and links Google Mobile Ads. Feature code can keep importing `AdMobKitCore` and talking to `AdSession`. Only the composition root needs `AdMobKit` and `GoogleAdNetwork`.

Linking and calling are separate. An app that links `AdMobKit` but never calls `enable` still gets no consent prompt, no tracking prompt, and no ad request. An app that never adds the `AdMobKit` product does not link the SDK at all.

## Host app setup

The host application, not this package, configures the AdMob application id and privacy metadata when ads are actually shipped:

```xml
<key>GADApplicationIdentifier</key>
<string>$(ADMOB_APP_ID)</string>
<key>NSUserTrackingUsageDescription</key>
<string>Explain why your app requests tracking authorization.</string>
```

Also add the `SKAdNetworkItems` entries required by Google and any mediation partners. Keep the list current using Google's [iOS quick start](https://developers.google.com/admob/ios/quick-start) and [privacy strategies](https://developers.google.com/admob/ios/privacy/strategies). Create the required privacy messages in the AdMob console before the first build that enables ads. See Google's [UMP setup guide](https://developers.google.com/admob/ios/privacy).

## Ads off

```swift
import AdMobKitCore

@MainActor
let ads = AdSession()

await ads.prepare()
let outcome = await ads.load(AdSlot(rawValue: "home-banner"))
// .notServed(.adsOff). No SDK calls.
```

`prepare`, `load`, `present`, and privacy options are safe to call. They return without touching a network.

## Ads on, later

```swift
import AdMobKit

ads.enable(
    EnabledAdPolicy(
        adUnits: [
            AdSlot(rawValue: "home-banner"): AdUnitConfiguration(
                format: .banner,
                productionAdUnitID: "ca-app-pub-…/…",
            ),
            AdSlot(rawValue: "level-complete"): AdUnitConfiguration(
                format: .interstitial,
                productionAdUnitID: "ca-app-pub-…/…",
            ),
        ],
        environmentPolicy: .automatic,
        trackingAuthorizationPolicy: .requestAfterConsent,
        consentRequirement: .required,
        frequency: .unlimited,
    ),
    network: GoogleAdNetwork(),
)
await ads.prepare()
```

`consentRequirement: .required` is the default. The kit does not skip the consent form in DEBUG or the Simulator. A preview or test that must not present the form passes `.assumedGranted` explicitly.

Full-screen ads:

```swift
if await ads.load(AdSlot(rawValue: "level-complete")) == .loaded {
    let outcome = await ads.present(AdSlot(rawValue: "level-complete"))
    // completed, rewarded(amount:), dismissed, or notServed(reason)
}
```

The session does not load the next ad by itself. Call `load` again when the next one should be cached.

Banner, from the `AdMobKit` product, after the session is on and `prepare()` has finished:

```swift
AdMobBanner(slot: AdSlot(rawValue: "home-banner"), session: ads, maximumHeight: 60)
    .frame(height: 60)
```

No banner view is created unless the session returns a banner authorization. Reserve height in the host layout when a banner should occupy space.

Ad-free:

```swift
ads.updateEntitlement(.adFree)
```

If `privacyOptionsRequired` is true after preparation, a visible control should call `await ads.presentPrivacyOptions()`.

Switch the screen on `servingStatus` (`.off`, `.adFree`, `.preparing`, `.denied`, `.ready`) instead of combining booleans.

Feature screens use `AdSlotBanner` from `AdMobKitCore`. It stays empty until the composition root installs a renderer.

## UI tests

Google's test ads make XCUITest flaky, and whether a real ad fills is the SDK's job. UI tests swap in `StandInAdNetwork`, which does not import or start Google Mobile Ads. The session still runs the same consent, off switch, cap, and show-order decisions. Only the last step is different: a plain banner of the requested height, and a full-screen page with a Close button. Rewarded formats also have an Earn reward button. There is no timer and no animation.

Arm it from the test. A release build ignores these flags (`INV-STAND-IN-NOT-IN-PRODUCTION`).

```swift
let app = XCUIApplication()
app.launchArguments.append("-AdMobKitStandIn")
// Optional error paths:
// app.launchEnvironment["ADMOB_KIT_STAND_IN_LOAD"] = "fail"
// app.launchEnvironment["ADMOB_KIT_STAND_IN_PRESENT"] = "fail"
app.launch()
```

Composition root, before any Google type is constructed:

```swift
if !AdComposition.useStandIn(on: ads, policy: policy) {
    #if canImport(GoogleMobileAds)
    ads.enable(policy, network: GoogleAdNetwork())
    GoogleAdInstaller.installBannerRenderer()
    #endif
}
```

An end-to-end target that must not link the SDK depends only on `AdMobKitCore`. `canImport(GoogleMobileAds)` is then false, so the live branch is not compiled.

| Identifier | What it is |
| --- | --- |
| `AdMobKit.StandIn.Banner` | Placeholder banner. Its height is the `maximumHeight` you passed. |
| `AdMobKit.StandIn.Fullscreen` | Full-screen stand-in. The accessibility label is the slot name. |
| `AdMobKit.StandIn.Close` | Close button. Interstitial and rewarded formats dismiss with `.dismissed` when this is tapped. |
| `AdMobKit.StandIn.EarnReward` | Rewarded and rewarded-interstitial only. Tap returns `.rewarded(amount:)`. |

The same constants are `StandInAccessibility` in `AdMobKitCore`.

## Environment safety

With `.automatic`:

- App Store and TestFlight observations use the host's production ids.
- Xcode installs and unknown distribution use Google's demo ids.
- There is no force-production policy.

Use `.test` to force demo ids. Always follow Google's [test ads guidance](https://developers.google.com/admob/ios/test-ads). Do not click live ads while testing. TestFlight uses production ids; do not tap those ads.

## Checks

Linux, from the repo root, with Swift 6.3 and Java 21:

```sh
python3 scripts/check_invariants.py
java -XX:+UseParallelGC -jar tla2tools.jar -workers auto \
  -config specs/AdServing.cfg specs/AdServing.tla
scripts/test-core.sh
scripts/check_swiftlint.sh
```

What each rule guarantees, in Japanese without assuming a math background: [docs/specs-ja.md](docs/specs-ja.md).

iOS adapter tests:

```sh
xcodebuild test \
  -scheme AdMobKit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=latest'
```

`xcodebuild -list` shows the scheme names. With both products present they follow the product names `AdMobKitCore` and `AdMobKit`.

## License

Swift AdMob Kit is available under the MIT License. See [LICENSE](LICENSE).

This is an independent, unofficial project. AdMob and Google Mobile Ads are trademarks of Google LLC.
