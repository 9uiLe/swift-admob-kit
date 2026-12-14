# Agent notes

Read `docs/DESIGN.md` before changing behavior. The Japanese notes for the same rules are `docs/specs-ja.md`.

## No top-level functions

Do not declare a free `func` at file scope. Put it on a struct or an enum as a `static` method. A caseless enum is the right namespace when there is no instance. Methods and extensions stay indented inside the type. Operator implementations, if one is required, stay on the type as well (`static func ==`); the lint rule does not treat `func ==` as a named function, and a new operator still should not be a free function.

SwiftLint enforces this with `no_top_level_function` in `.swiftlint.yml` (error). CI runs `scripts/check_swiftlint.sh` on every pull request. That script lints the repo and also checks that a sample top-level function fails while methods, extensions, and an operator declaration pass. A violation fails the build.

Linux needs SourceKit from the Swift toolchain:

```sh
export LINUX_SOURCEKIT_LIB_PATH=/opt/swift-6.3.3-RELEASE-ubuntu24.04/usr/lib/libsourcekitdInProc.so
export LD_LIBRARY_PATH=/opt/swift-6.3.3-RELEASE-ubuntu24.04/usr/lib
SWIFTLINT=/path/to/swiftlint scripts/check_swiftlint.sh
```

The script fills `LINUX_SOURCEKIT_LIB_PATH` from `/opt/swift-*/usr/lib` when it is unset. Use SwiftLint 0.65.1 or newer. The static binary skips this rule because it has no SourceKit; use the regular `swiftlint` binary.

## Specs that must keep passing

`specs/invariants.json` is the index. Every id there is a rule in `docs/specs-ja.md` and in `Tests/AdMobKitCoreTests`. Ids marked `tla` are also in `specs/AdServing.tla`.

Do not weaken a rule to make a change pass. If the product rule is intentionally changing, update the TLA+ model, the Swift tests, `specs/invariants.json`, and `docs/specs-ja.md` in the same change. `scripts/check_invariants.py` fails when those drift.

Before sending a behavior change, from the repo root:

```sh
python3 scripts/check_invariants.py
java -XX:+UseParallelGC -jar /path/to/tla2tools.jar -workers auto \
  -config specs/AdServing.cfg specs/AdServing.tla
scripts/test-core.sh
scripts/check_swiftlint.sh
```

`scripts/test-core.sh` sets `SWIFT_ADMOB_KIT_GOOGLE=0` so Linux does not build Google Mobile Ads, then restores `Package.resolved`. Leave that variable unset for an iOS build that includes the adapter. A bare `swift test` with the variable set rewrites the lockfile.

`proofs/` is a Lean 4 project (toolchain pinned in `proofs/lean-toolchain`, no Mathlib). It proves the decision rules for every event list, with no `sorry`, `admit`, or `axiom`. CI job `lean-proofs` builds it and greps for those words. Plain Japanese for each theorem is `docs/proofs-ja.md`. The Lean model is not the Swift code; the Swift tests still have to pass.

## Boundaries

- `Sources/AdMobKitCore` must not import Google Mobile Ads, UIKit, SwiftUI, StoreKit, or App Tracking Transparency.
- Authorizations are minted only by `AdServingState`. Do not add a public initializer.
- The session reserves state synchronously, then performs at most the one port call that reserve allowed. A late result with an old generation must not become inventory.
- Ads off, consent not allowed, and ad-free never request or show a new ad.
- Do not add a force-production environment policy.
- Do not commit production ad unit ids. Google's public demo ids are the only unit ids that belong in this repo.
- UI tests use `StandInAdNetwork` via `AdComposition.useStandIn`, armed with `-AdMobKitStandIn` or `ADMOB_KIT_STAND_IN=1`. Do not point UI tests at Google test ads. `INV-STAND-IN-NOT-IN-PRODUCTION` (`specs/StandInGuard.tla`) must keep passing: a release build cannot arm the stand-in, and a production unit id must not show stand-in UI.
