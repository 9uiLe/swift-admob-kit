# Contributing

Issues and focused pull requests are welcome.

## Development

The decision core tests on Linux with Swift 6.3 and Java 21 (for TLC). The Google adapter needs Xcode 26+, Swift 6.3+, and an iOS 26 Simulator.

```bash
python3 scripts/check_invariants.py

java -XX:+UseParallelGC -jar tla2tools.jar -workers auto \
  -config specs/AdServing.cfg specs/AdServing.tla

scripts/test-core.sh

scripts/check_swiftlint.sh

xcodebuild test \
  -scheme SwiftAdMobKit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=latest'
```

`SWIFT_ADMOB_KIT_GOOGLE=0` omits the iOS-only Google SDK so the core can build on Linux. Leave it unset for the Xcode build.

Do not add a top-level `func`. Put functions on a type as `static` methods. `.swiftlint.yml` rejects file-scope functions and CI runs that check.

Keep these rules intact. Their ids and owners are in `specs/invariants.json` and `docs/DESIGN.md`.

- Production ad unit IDs belong to host apps and must not be committed.
- Google SDK objects stay inside the iOS adapter, on the main actor.
- Unknown distribution environments resolve to Google demo IDs. There is no force-production policy.
- Ads off, unresolved consent, and ad-free never request or show a new ad.
- Public types must not depend on an app's domain or presentation modules.

Do not use live ads for automated or manual interaction testing.
