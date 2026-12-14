# Design

`AdMobKit` decides whether an ad may be requested or shown, and only then talks to Google Mobile Ads. The app this library is for launches with ads fully off. The same call sites stay in place. Turning ads on later is a composition-root change: pass an enabled policy and the Google adapter. Until that day the core never starts the SDK, never presents a consent or tracking prompt, and does not need the SDK linked.

## Problem

A SwiftUI app wants ad call sites written early, without any ad SDK side effect, and a small switch later when daily use is high enough to turn ads on. Consent (UMP), App Tracking Transparency, an ad-free entitlement, and an explicit off switch have to be part of that switch. They cannot be comments around a client that always starts Google Mobile Ads.

## What this library does not do

- It does not choose the product's price, reward economy, or screen layout.
- It does not style banners. The host reserves space.
- It does not ship a way to force production ad unit ids. Unknown distribution uses Google's public demo ids.
- It does not keep frequency, consent, or the off switch inside the Google adapter. Those are decisions.
- It does not reload an ad by itself after one is dismissed. The host asks for the next load.
- It does not link Google Mobile Ads for an app that depends only on `AdMobKitCore`.

## Concepts

**Off or on.** `AdSession()` is off. `enable(_:network:)` turns ads on and installs the adapter. `disable()` turns them off again. Off means no consent form, no tracking prompt, no SDK start, and no load.

**Entitlement.** `standard` or `adFree`. Ad-free drops a cached or in-flight load and refuses new ones. A presentation that is already on screen may finish. The consent answer is kept, so removing ad-free later does not forget it.

**Consent.** `required` (the default) gathers the UMP form before any request. `assumedGranted` is an explicit host assertion that consent is already settled; the kit does not infer that from DEBUG or the Simulator. Denial blocks requests. A failed gather is retryable on the next `prepare()` and is not treated as denial. Cancellation is not denial.

**Tracking.** When the policy says `requestAfterConsent`, ATT runs only after the form has finished or consent was assumed, and only while ads are on and the person is not ad-free. Ads can still be requested if ATT is denied; that is a non-personalized request, not a consent bypass.

**Environment.** `automatic` maps App Store and TestFlight observations to production ids and Xcode or unknown observations to demo ids. `test` always uses demo ids. The adapter parses StoreKit into a `DistributionObservation`. The core maps that fact to a unit id.

**Frequency.** `unlimited` adds no cap. `atMostPerSession(n)` limits successful fullscreen presentations per slot since the latest `enable`. A presentation that fails before completion does not consume the cap. Values below zero are treated as zero. Banners are not counted.

**Authorization.** `LoadAuthorization`, `PresentAuthorization`, and `BannerAuthorization` are minted only by the decision state. Their initializers are not public. The network port's load and present methods require them. Another module cannot invent a permit.

**Outcomes.** Load and present return a closed enum, not a `Bool`. `notServed` carries a reason (`adsOff`, `adFree`, `consentUnresolved`, `consentDenied`, and the rest). `ServingStatus` is the same idea for "what can the screen rely on right now?".

## Shape

```text
host screens
    |
    v
AdSession                  imperative shell, MainActor
    |
    |  synchronous reserve, then at most one port call
    v
AdServingState             pure value, no SDK, builds on Linux
    |
    v
AdNetworkPort
    |-- NoAdNetwork         backstop; a correct session does not call it
    +-- GoogleAdNetwork     iOS only, in the AdMobKit product
```

`AdMobKitCore` depends on Foundation. `AdMobKit` depends on the core and on Google Mobile Ads, and re-exports the core. Banner UI lives in the adapter product, because it is UIKit. While ads are off, the app does not need that product.

Linking and calling are different:

- Depend on `AdMobKitCore` only, and the Google SDK is not linked.
- Depend on `AdMobKit` but leave the session off, and the SDK is linked but the session does not call it.
- `enable` with `GoogleAdNetwork` is the switch that allows calls, still subject to consent, entitlement, and frequency.

## Decisions the host passes as data

On or off, the unit map, test versus automatic environment, whether ATT is requested, whether consent is required or already assumed, the frequency cap, and the ad-free entitlement are values. The core does not ask the host to interpret an ad result into the next ad operation. The host switches on the outcome and decides the screen. A handler protocol would fit if a later policy had several legitimate answers the core must not pick. That is not this contract, so there is no handler.

## Operation rules

The session is `@MainActor`. Check-and-reserve happens in one synchronous turn of `AdServingState` before any `await`. A result that arrives after the reserve was revoked carries the old generation and does not fill inventory.

| Operation | Needs a prior permit from the host | Conflict | While one is in flight | If the caller is cancelled |
| --- | --- | --- | --- | --- |
| `prepare` | No | The whole session | A second `prepare` waits for the same attempt | Gathering returns to unresolved. That is not a denial. |
| `load` | No. The session mints a load authorization or refuses. | One slot | A second load is refused | The in-flight load is not marked loaded |
| `present` | No. The session mints a present authorization only for a loaded ad. | One slot | A second present is refused | The presentation runs to completion because it may already be on screen |
| `enable` / `disable` / entitlement | No | The session | Drops a cached or in-flight load. An on-screen presentation may finish. | — |
| Privacy options | Only when the core says the form is required | The session | — | — |

A show that was started under an older enablement does not consume the new enablement's cap.

## Where each guarantee lives

Each rule has one mechanical home so a later change does not have to "fix" the same claim in the banner, the adapter, and the core. The index is `specs/invariants.json`.

| Home | What it owns |
| --- | --- |
| Authorization types (`internal` initializers) | A caller outside this module cannot mint a permit. |
| `specs/AdServing.tla`, checked by TLC | The decision state: off, consent, ad-free, order, frequency, ATT after the form, SDK after consent, stale callbacks. |
| Core tests | The same rules executed on `AdServingState` and on `AdSession` with a spy port, plus unit-id selection, which is a finite lookup rather than a long-lived state machine. |
| `docs/specs-ja.md` | The same ids, in everyday Japanese. |
| Adapter | Parses StoreKit, UMP, ATT, and Google callbacks into the observations the core already understands. It does not re-decide them. |

The Swift checks and the TLA+ model are separate texts on purpose. Changing only the implementation fails the Swift tests. Changing only the model fails TLC or the id index. Removing a rule from one place and not the others fails `scripts/check_invariants.py`.

## Ideas taken from Decision Contract Architecture

The reference is [9uiLe/decision-cntract-architecture](https://github.com/9uiLe/decision-cntract-architecture). `9uiLe/decision-contract-architecture` is not a repository this account can see. The notes below are the ideas that were used. None of that repository's code, coordinators, or scenarios were copied.

- A public operation publishes its precondition, its result, and what may happen next, as types the caller has to read. Here those are `PrepareDirective`, `LoadDecision`, `PresentDecision`, `ServingStatus`, and `NotServedReason`.
- Closed results are switched without a leftover `default`, so a new reason fails compilation at the session.
- A capability is a value only the core mints. Here it is called an authorization and is required by the port.
- Facts from outside are parsed once at the boundary (`DistributionObservation`, consent results) and the core does not re-read StoreKit or UMP.
- The decision is a pure value. The session is the shell that performs the single port call the decision allowed.
- The reserve and the later observation are matched by generation, so a late callback cannot fill inventory after ads were turned off or the person became ad-free.
- Each guarantee has one owner. The screen does not re-test the core's rule.

## Specifications

Plain-language notes: [specs-ja.md](specs-ja.md).

```sh
python3 scripts/check_invariants.py
java -XX:+UseParallelGC -jar tla2tools.jar -workers auto -config specs/AdServing.cfg specs/AdServing.tla
scripts/test-core.sh
scripts/check_swiftlint.sh
java -XX:+UseParallelGC -jar tla2tools.jar -workers auto \
  -config specs/StandInGuard.cfg specs/StandInGuard.tla
```

## UI-test stand-in

`StandInAdNetwork` implements the same port as Google, without importing it. `AdComposition.useStandIn` turns it on only when a debug process was launched with `-AdMobKitStandIn` or `ADMOB_KIT_STAND_IN=1`. Release builds ignore that flag. The stand-in reports an Xcode distribution, so unit ids stay on Google's demo ids, and it refuses to show UI for any other id (`INV-STAND-IN-NOT-IN-PRODUCTION`). Feature screens keep calling `AdSession` and `AdSlotBanner`. Identifiers and the launch flags are in the README.

TLC explores a finite model (one fullscreen slot, caps 0, 1, 2, and unlimited, two enablements). The Swift test explores the real `AdServingState` with the same bounds made explicit so the search finishes. Unit-id selection is exhaustive over the observation enum in Swift; it is not duplicated in the TLA+ model.

Google Mobile Ads, UMP, ATT, and SwiftUI banners are iOS-only. Linux CI builds and tests the core and runs TLC and SwiftLint. It does not compile the adapter.
