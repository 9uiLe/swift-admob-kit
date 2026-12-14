import Foundation

/// Guarantee ids shared with `specs/*.tla`, `specs/invariants.json`, and `docs/specs-ja.md`.
enum InvariantID: String, CaseIterable {
    case offNoServe = "INV-OFF-NO-SERVE"
    case consentBeforeRequest = "INV-CONSENT-BEFORE-REQUEST"
    case adFreeNoInventory = "INV-ADFREE-NO-INVENTORY"
    case showOrder = "INV-SHOW-ORDER"
    case frequency = "INV-FREQUENCY"
    case attAfterConsent = "INV-ATT-AFTER-CONSENT"
    case sdkAfterConsent = "INV-SDK-AFTER-CONSENT"
    case staleLoad = "INV-STALE-LOAD"
    case unknownEnvironmentIsTest = "INV-UNKNOWN-ENV-IS-TEST"
    case portObeysDecision = "INV-PORT-OBEYS-DECISION"
    case oneLoad = "INV-ONE-LOAD"
    case prepareOffIsNop = "INV-PREPARE-OFF-IS-NOP"
    case revokeDropsInventory = "INV-REVOKE-DROPS-INVENTORY"
    case failDoesNotSpendCap = "INV-FAIL-DOES-NOT-SPEND-CAP"
    case prepareAttemptIsFinite = "INV-PREPARE-ATTEMPT-IS-FINITE"
    case standInNotInProduction = "INV-STAND-IN-NOT-IN-PRODUCTION"
}
