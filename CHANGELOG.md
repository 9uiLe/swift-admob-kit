# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-14

### Migration

`AdMobClient` is gone. Create `AdSession()` and leave it off until ads ship. At the composition root, call `enable(EnabledAdPolicy(...), network: GoogleAdNetwork())`. Replace `AdMobConfiguration` with `EnabledAdPolicy`, `AdMobFormat` with `AdFormat`, and `unavailable` with `notServed`. `prepare()` no longer skips consent in DEBUG or the Simulator; pass `consentRequirement: .assumedGranted` when that is what you want. After a fullscreen ad, call `load` again. The kit does not reload by itself.

### Changed

- Split the package into `AdMobKitCore` (no Google SDK; builds on Linux) and `AdMobKit` (iOS adapter, re-exports the core).
- Replaced `AdMobClient` with `AdSession`. A new session is off until `enable(_:network:)`.
- Replaced `AdMobConfiguration` with `EnabledAdPolicy`.
- Renamed `AdMobFormat` to `AdFormat`.
- Load and present results are now `notServed(NotServedReason)` instead of `unavailable(AdUnavailableReason)`.
- `prepare()` no longer skips consent in DEBUG or the Simulator. Pass `consentRequirement: .assumedGranted` when that is intended.
- A failed consent gather is retryable on the next `prepare()`. It is not a permanent failure and it is not a denial.
- Removed the automatic reload after a fullscreen presentation. Call `load` again to cache the next ad.
- A second `load` while an ad is already loaded returns `.alreadyLoaded` instead of replacing it.
- `AdMobBanner` takes an `AdSession`.
- Removed `isReady` and `waitUntilReady`. Use `servingStatus` and `prepare()`.

### Added

- Explicit off, ad-free, consent, tracking, and frequency decisions in the core.
- Authorizations minted only by the decision state and required by the network port.
- Optional `FrequencyPolicy.atMostPerSession`. The default remains unlimited. A failed presentation does not consume the cap.
- `GoogleAdNetwork` as the iOS adapter. `NoAdNetwork` is the stand-in when no adapter is installed.
- A TLA+ model of the decision rules, checked by TLC, plus exhaustive Swift checks of the same rules.
- SwiftLint rule `no_top_level_function`, run in CI.
- `StandInAdNetwork` and `AdSlotBanner` for UI tests. The stand-in does not link Google Mobile Ads. A release build cannot arm it, and it will not show UI for a production unit id.
- `GoogleAdNetwork.startSDK()` disables mediation-adapter initialization before starting Google Mobile Ads. Partner SDKs are not started by this package.
- `Examples/StandInSample`, an app that links only the core and arms the stand-in from `-AdMobKitStandIn` or `ADMOB_KIT_STAND_IN=1`.

## [0.1.0] - 2026-07-11

### Added

- MainActor-isolated `AdMobClient` for SDK startup, consent, loading, presentation, and reloads.
- Host-defined `AdSlot` and injected production unit configuration.
- Fail-safe automatic environment resolution with internal Google demo IDs.
- SwiftUI adaptive banner support.
- Interstitial, rewarded, and rewarded-interstitial support.
- Optional App Tracking Transparency authorization and UMP privacy options.
