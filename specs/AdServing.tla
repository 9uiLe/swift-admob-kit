------------------------------ MODULE AdServing ------------------------------
(***************************************************************************)
(* Ad serving decision model.                                              *)
(*                                                                         *)
(* This is the specification of the platform-independent decision core.   *)
(* It is not the Google SDK and it does not describe banner layout.       *)
(* Swift's AdServingState is the implementation that must stay consistent *)
(* with the rules named INV-* below. Plain-language meanings:             *)
(* docs/specs-ja.md                                                        *)
(*                                                                         *)
(* One fullscreen slot. Host policy (cap, tracking, consent assumption)    *)
(* is chosen at the start and then held fixed so the check stays finite.  *)
(* "99" means the host set no frequency cap. Successful shows stop being  *)
(* explored past the state constraint; that bound is not a product cap.   *)
(***************************************************************************)

EXTENDS Integers

VARIABLES
  mode,             \* "off" | "on"
  entitlement,      \* "standard" | "adFree"
  consent,          \* "na" | "unresolved" | "gathering" | "allowed" | "denied"
  phase,            \* "idle" | "loading" | "loaded" | "presenting"
  sdk,              \* BOOLEAN, sticky once started
  att,              \* "idle" | "done" for the current enablement
  shows,            \* successful fullscreen presentations counted for this enablement
  cap,              \* 0 | 1 | 2 | 99 (99 = unlimited)
  tracking,         \* "skip" | "request"
  assumption,       \* "required" | "assumed"
  formDone,         \* consent form finished, or consent was explicitly assumed, this enablement
  everAllowed,      \* TRUE once consent has been allowed at least once; StartSDK must not set this
  envReady,         \* serving environment has been resolved for this enablement
  ticket,           \* "none" | "live"  (the load the core is still willing to accept)
  orphan,           \* an old load callback is still in flight and must not fill inventory
  policyEpoch,      \* bumped each time ads are turned on
  presentEpoch      \* epoch captured when a presentation starts

vars == <<mode, entitlement, consent, phase, sdk, att, shows, cap, tracking,
          assumption, formDone, everAllowed, envReady, ticket, orphan,
          policyEpoch, presentEpoch>>

policy == <<cap, tracking, assumption>>

Caps == {0, 1, 2, 99}
Trackings == {"skip", "request"}
Assumptions == {"required", "assumed"}
Modes == {"off", "on"}
Entitlements == {"standard", "adFree"}
Consents == {"na", "unresolved", "gathering", "allowed", "denied"}
Phases == {"idle", "loading", "loaded", "presenting"}
Atts == {"idle", "done"}
Tickets == {"none", "live"}

\* 99 is "no cap". Any other value is the maximum number of successful shows.
CapLimit(c) == IF c = 99 THEN 100 ELSE c
UnderCap == shows < CapLimit(cap)
TrackingSettled == tracking = "skip" \/ att = "done"

Eligible ==
  /\ mode = "on"
  /\ entitlement = "standard"
  /\ consent = "allowed"
  /\ sdk = TRUE
  /\ envReady

TypeOK ==
  /\ mode \in Modes
  /\ entitlement \in Entitlements
  /\ consent \in Consents
  /\ phase \in Phases
  /\ sdk \in BOOLEAN
  /\ att \in Atts
  /\ shows \in 0..4
  /\ cap \in Caps
  /\ tracking \in Trackings
  /\ assumption \in Assumptions
  /\ formDone \in BOOLEAN
  /\ everAllowed \in BOOLEAN
  /\ envReady \in BOOLEAN
  /\ ticket \in Tickets
  /\ orphan \in BOOLEAN
  /\ policyEpoch \in 0..3
  /\ presentEpoch \in 0..3

Init ==
  /\ mode = "off"
  /\ entitlement = "standard"
  /\ consent = "na"
  /\ phase = "idle"
  /\ sdk = FALSE
  /\ att = "idle"
  /\ shows = 0
  /\ cap \in Caps
  /\ tracking \in Trackings
  /\ assumption \in Assumptions
  /\ formDone = FALSE
  /\ everAllowed = FALSE
  /\ envReady = FALSE
  /\ ticket = "none"
  /\ orphan = FALSE
  /\ policyEpoch = 0
  /\ presentEpoch = 0

\* Drop a cached or in-flight load. A presentation already on screen stays up.
DropInventory ==
  IF phase = "loading" THEN
    /\ phase' = "idle"
    /\ ticket' = "none"
    /\ orphan' = TRUE
  ELSE IF phase = "loaded" THEN
    /\ phase' = "idle"
    /\ UNCHANGED <<ticket, orphan>>
  ELSE
    UNCHANGED <<phase, ticket, orphan>>

TurnOff ==
  /\ mode = "on"
  /\ mode' = "off"
  /\ consent' = "na"
  /\ formDone' = FALSE
  /\ att' = "idle"
  /\ envReady' = FALSE
  /\ DropInventory
  /\ UNCHANGED <<entitlement, sdk, shows, everAllowed, policyEpoch, presentEpoch, policy>>

TurnOn ==
  /\ mode = "off"
  /\ mode' = "on"
  /\ policyEpoch' = policyEpoch + 1
  /\ shows' = 0
  /\ envReady' = FALSE
  /\ att' = "idle"
  /\ IF assumption = "assumed" THEN
       /\ consent' = "allowed"
       /\ formDone' = TRUE
       /\ everAllowed' = TRUE
     ELSE
       /\ consent' = "unresolved"
       /\ formDone' = FALSE
       /\ UNCHANGED everAllowed
  /\ DropInventory
  /\ UNCHANGED <<entitlement, sdk, presentEpoch, policy>>

SetAdFree ==
  /\ entitlement = "standard"
  /\ entitlement' = "adFree"
  /\ DropInventory
  /\ UNCHANGED <<mode, consent, sdk, att, shows, formDone, everAllowed, envReady,
                 policyEpoch, presentEpoch, policy>>

SetStandard ==
  /\ entitlement = "adFree"
  /\ entitlement' = "standard"
  /\ UNCHANGED <<mode, consent, phase, sdk, att, shows, formDone, everAllowed,
                 envReady, ticket, orphan, policyEpoch, presentEpoch, policy>>

BeginGather ==
  /\ mode = "on"
  /\ entitlement = "standard"
  /\ assumption = "required"
  /\ consent = "unresolved"
  /\ consent' = "gathering"
  /\ UNCHANGED <<mode, entitlement, phase, sdk, att, shows, formDone, everAllowed,
                 envReady, ticket, orphan, policyEpoch, presentEpoch, policy>>

FinishGather(result) ==
  /\ consent = "gathering"
  /\ result \in {"allowed", "denied", "failed"}
  /\ CASE result = "allowed" ->
           /\ consent' = "allowed"
           /\ formDone' = TRUE
           /\ everAllowed' = TRUE
       [] result = "denied" ->
           /\ consent' = "denied"
           /\ formDone' = TRUE
           /\ UNCHANGED everAllowed
       [] result = "failed" ->
           /\ consent' = "unresolved"
           /\ UNCHANGED <<formDone, everAllowed>>
  /\ UNCHANGED <<mode, entitlement, phase, sdk, att, shows, envReady, ticket,
                 orphan, policyEpoch, presentEpoch, policy>>

RequestATT ==
  /\ mode = "on"
  /\ entitlement = "standard"
  /\ tracking = "request"
  /\ formDone = TRUE
  /\ consent \in {"allowed", "denied"}
  /\ att = "idle"
  /\ att' = "done"
  /\ UNCHANGED <<mode, entitlement, consent, phase, sdk, shows, formDone, everAllowed,
                 envReady, ticket, orphan, policyEpoch, presentEpoch, policy>>

ResolveEnv ==
  /\ mode = "on"
  /\ entitlement = "standard"
  /\ consent = "allowed"
  /\ formDone = TRUE
  /\ TrackingSettled
  /\ envReady = FALSE
  /\ envReady' = TRUE
  /\ UNCHANGED <<mode, entitlement, consent, phase, sdk, att, shows, formDone,
                 everAllowed, ticket, orphan, policyEpoch, presentEpoch, policy>>

\* INV-SDK-AFTER-CONSENT is also an action property below. This action must not
\* set everAllowed; that flag is only a record of a prior consent result.
StartSDK ==
  /\ mode = "on"
  /\ entitlement = "standard"
  /\ consent = "allowed"
  /\ formDone = TRUE
  /\ TrackingSettled
  /\ envReady = TRUE
  /\ sdk = FALSE
  /\ sdk' = TRUE
  /\ UNCHANGED everAllowed
  /\ UNCHANGED <<mode, entitlement, consent, phase, att, shows, formDone,
                 envReady, ticket, orphan, policyEpoch, presentEpoch, policy>>

Load ==
  /\ Eligible
  /\ phase = "idle"
  /\ ticket = "none"
  /\ UnderCap
  /\ phase' = "loading"
  /\ ticket' = "live"
  /\ UNCHANGED <<mode, entitlement, consent, sdk, att, shows, formDone, everAllowed,
                 envReady, orphan, policyEpoch, presentEpoch, policy>>

LoadSuccess ==
  /\ phase = "loading"
  /\ ticket = "live"
  /\ phase' = "loaded"
  /\ ticket' = "none"
  /\ UNCHANGED <<mode, entitlement, consent, sdk, att, shows, formDone, everAllowed,
                 envReady, orphan, policyEpoch, presentEpoch, policy>>

LoadFail ==
  /\ phase = "loading"
  /\ ticket = "live"
  /\ phase' = "idle"
  /\ ticket' = "none"
  /\ UNCHANGED <<mode, entitlement, consent, sdk, att, shows, formDone, everAllowed,
                 envReady, orphan, policyEpoch, presentEpoch, policy>>

\* A callback from a load the core has already dropped.
OrphanArrives ==
  /\ orphan = TRUE
  /\ orphan' = FALSE
  /\ UNCHANGED <<mode, entitlement, consent, phase, sdk, att, shows, formDone,
                 everAllowed, envReady, ticket, policyEpoch, presentEpoch, policy>>

Show ==
  /\ Eligible
  /\ phase = "loaded"
  /\ UnderCap
  /\ phase' = "presenting"
  /\ presentEpoch' = policyEpoch
  /\ UNCHANGED <<mode, entitlement, consent, sdk, att, shows, formDone, everAllowed,
                 envReady, ticket, orphan, policyEpoch, policy>>

DismissSuccess ==
  /\ phase = "presenting"
  /\ phase' = "idle"
  /\ IF mode = "on" /\ presentEpoch = policyEpoch THEN
       shows' = shows + 1
     ELSE
       UNCHANGED shows
  /\ presentEpoch' = 0
  /\ UNCHANGED <<mode, entitlement, consent, sdk, att, formDone, everAllowed,
                 envReady, ticket, orphan, policyEpoch, policy>>

DismissFail ==
  /\ phase = "presenting"
  /\ phase' = "idle"
  /\ presentEpoch' = 0
  /\ UNCHANGED shows
  /\ UNCHANGED <<mode, entitlement, consent, sdk, att, formDone, everAllowed,
                 envReady, ticket, orphan, policyEpoch, policy>>

PrivacyRevoke ==
  /\ mode = "on"
  /\ consent = "allowed"
  /\ consent' = "denied"
  /\ DropInventory
  /\ UNCHANGED <<mode, entitlement, sdk, att, shows, formDone, everAllowed,
                 envReady, policyEpoch, presentEpoch, policy>>

Next ==
  \/ TurnOff
  \/ TurnOn
  \/ SetAdFree
  \/ SetStandard
  \/ BeginGather
  \/ \E result \in {"allowed", "denied", "failed"}: FinishGather(result)
  \/ RequestATT
  \/ ResolveEnv
  \/ StartSDK
  \/ Load
  \/ LoadSuccess
  \/ LoadFail
  \/ OrphanArrives
  \/ Show
  \/ DismissSuccess
  \/ DismissFail
  \/ PrivacyRevoke

Spec == Init /\ [][Next]_vars

\* Exploration bound only. Not a product cap and not a rule the app relies on.
StateConstraint == shows <= 3 /\ policyEpoch <= 2

-----------------------------------------------------------------------------
\* State rules. Each name is the guarantee id documented in docs/specs-ja.md.

\* INV-OFF-NO-SERVE
\* Ads off: no consent session, no tracking request, no resolved environment,
\* and no cached or in-flight load. A presentation that already started may finish.
InvOffNoServe ==
  mode = "off" =>
    /\ consent = "na"
    /\ formDone = FALSE
    /\ att = "idle"
    /\ envReady = FALSE
    /\ phase \notin {"loading", "loaded"}

\* INV-CONSENT-BEFORE-REQUEST
\* A load in flight or a filled cache exists only when serving is currently allowed.
\* "Allowed" includes a resolved environment and a started SDK, which themselves
\* follow consent. An on-screen presentation may outlive a later revoke.
InvConsentBeforeRequest ==
  phase \in {"loading", "loaded"} => Eligible

\* INV-ADFREE-NO-INVENTORY
InvAdFreeNoInventory ==
  entitlement = "adFree" => phase \notin {"loading", "loaded"}

\* INV-SHOW-ORDER
\* Loading is exactly one live ticket. A cache has no live ticket.
\* Presenting is not a second load. Idle is not a cache.
InvShowOrder ==
  /\ (phase = "loading") => ticket = "live"
  /\ (phase = "loaded") => ticket = "none"
  /\ (phase = "idle") => ticket = "none"
  /\ (phase = "presenting") => ticket = "none"

\* INV-FREQUENCY
\* A finite cap bounds successful shows. Cap 99 is unlimited and is not bounded here.
\* The model constraint shows <= 3 only keeps the check finite.
InvFrequency ==
  cap # 99 => shows <= cap

\* INV-ATT-AFTER-CONSENT
\* Tracking is marked done only after the consent form (or an explicit assumption)
\* is done for this enablement. Environment resolution, which gates loads after the
\* SDK is up, waits until tracking is settled when the host asked for ATT.
InvAttAfterConsent ==
  /\ (att = "done") => formDone
  /\ envReady => TrackingSettled

\* INV-SDK-AFTER-CONSENT
\* The SDK flag is sticky, so a later disable does not clear it. It must still be
\* the case that consent was allowed before it could ever become true.
\* StartSDK is forbidden from setting everAllowed (see the action property).
InvSdkAfterConsent ==
  sdk => everAllowed

\* INV-STALE-LOAD
\* An orphan callback is not a live ticket and is not itself inventory.
\* The action property below says the callback does not change phase or shows.
InvStaleLoad ==
  orphan => ticket # "live" \/ phase = "loading"

\* INV-ONE-LOAD
\* Restated with the order rules: there is no second ticket. Kept as its own
\* conjunct so the id has a single owner in this file.
InvOneLoad ==
  ticket = "live" => phase = "loading"

\* INV-REVOKE-DROPS-INVENTORY
\* Denied consent does not keep a cache or an in-flight load the core will accept.
InvRevokeDropsInventory ==
  consent \in {"denied", "na"} => phase \notin {"loading", "loaded"}

\* INV-PREPARE-OFF-IS-NOP is InvOffNoServe plus the action property that gathering
\* cannot start while ads are off (BeginGather requires mode = "on").

Inv ==
  /\ InvOffNoServe
  /\ InvConsentBeforeRequest
  /\ InvAdFreeNoInventory
  /\ InvShowOrder
  /\ InvFrequency
  /\ InvAttAfterConsent
  /\ InvSdkAfterConsent
  /\ InvStaleLoad
  /\ InvOneLoad
  /\ InvRevokeDropsInventory

-----------------------------------------------------------------------------
\* Action rules. These are separate formulas from the actions so that editing
\* only the action (for example, counting a failed show) makes the check fail.

\* INV-FAIL-DOES-NOT-SPEND-CAP
InvFailDoesNotSpendCap ==
  [][DismissFail => UNCHANGED shows]_vars

\* INV-STALE-LOAD (action half)
InvStaleCallbackIsIgnored ==
  [][OrphanArrives => UNCHANGED <<phase, shows, ticket, consent, sdk>>]_vars

\* INV-CONSENT-BEFORE-REQUEST (action half)
InvLoadRequiresEligible ==
  [][Load => Eligible]_vars

\* INV-SHOW-ORDER (action half): a show starts from a filled cache only.
InvShowRequiresLoaded ==
  [][Show => (phase = "loaded" /\ Eligible /\ UnderCap)]_vars

\* INV-SDK-AFTER-CONSENT (action half)
InvStartSdkGuard ==
  [][StartSDK =>
      (mode = "on" /\ entitlement = "standard" /\ consent = "allowed"
       /\ formDone /\ TrackingSettled /\ envReady /\ UNCHANGED everAllowed)]_vars

\* INV-ATT-AFTER-CONSENT (action half)
InvRequestAttGuard ==
  [][RequestATT =>
      (mode = "on" /\ entitlement = "standard" /\ tracking = "request"
       /\ formDone /\ consent \in {"allowed", "denied"})]_vars

\* INV-PREPARE-OFF-IS-NOP (action half)
InvGatherRequiresOn ==
  [][BeginGather => (mode = "on" /\ entitlement = "standard" /\ assumption = "required")]_vars

\* INV-FREQUENCY (action half): accepting a show does not increment past a finite cap.
\* The increment happens when the presentation ends successfully, and only for the
\* enablement that started it.
InvSuccessfulShowStaysWithinCap ==
  [][DismissSuccess => (shows' <= CapLimit(cap) \/ cap = 99)]_vars

=============================================================================
