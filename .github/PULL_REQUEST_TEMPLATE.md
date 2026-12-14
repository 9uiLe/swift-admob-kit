## Summary

<!-- What changed and why? -->

## Migration

<!-- Breaking API changes, if any, and how a host app moves over. -->

## Validation

- [ ] `python3 scripts/check_invariants.py`
- [ ] TLC: `java -jar tla2tools.jar -config specs/AdServing.cfg specs/AdServing.tla`
- [ ] `scripts/test-core.sh`
- [ ] `scripts/check_swiftlint.sh`
- [ ] `xcodebuild test -scheme SwiftAdMobKit -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=latest'`
- [ ] No production ad unit IDs were added
- [ ] Unknown distribution still resolves to Google demo IDs
- [ ] Guarantee ids in `specs/invariants.json`, the TLA+ model, the Swift tests, and `docs/specs-ja.md` still match
