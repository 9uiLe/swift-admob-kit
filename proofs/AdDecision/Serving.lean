/-
Decision core. Mirrors `specs/AdServing.tla` and `AdServingState`.
One fullscreen slot. Policy (cap, tracking, consent assumption) is fixed for a run.
Counts and event lists are unbounded: there is no exploration cutoff.
-/

namespace AdDecision

inductive Mode where
  | off
  | on
  deriving DecidableEq, Repr

inductive Entitlement where
  | standard
  | adFree
  deriving DecidableEq, Repr

inductive Consent where
  | na
  | unresolved
  | gathering
  | allowed
  | denied
  deriving DecidableEq, Repr

inductive Phase where
  | idle
  | loading
  | loaded
  | presenting
  deriving DecidableEq, Repr

inductive Att where
  | idle
  | done
  deriving DecidableEq, Repr

inductive Cap where
  | limited (n : Nat)
  | unlimited
  deriving DecidableEq, Repr

inductive Tracking where
  | skip
  | request
  deriving DecidableEq, Repr

inductive Assumption where
  | required
  | assumed
  deriving DecidableEq, Repr

inductive Ticket where
  | none
  | live
  deriving DecidableEq, Repr

inductive GatherResult where
  | allowed
  | denied
  | failed
  deriving DecidableEq, Repr

structure Policy where
  cap : Cap
  tracking : Tracking
  assumption : Assumption
  deriving DecidableEq, Repr

structure State where
  mode : Mode
  entitlement : Entitlement
  consent : Consent
  phase : Phase
  sdk : Bool
  att : Att
  shows : Nat
  policy : Policy
  formDone : Bool
  everAllowed : Bool
  envReady : Bool
  ticket : Ticket
  orphan : Bool
  policyEpoch : Nat
  presentEpoch : Nat
  earned : Option Nat
  sawImpression : Bool
  deriving DecidableEq, Repr

def init (p : Policy) : State where
  mode := .off
  entitlement := .standard
  consent := .na
  phase := .idle
  sdk := false
  att := .idle
  shows := 0
  policy := p
  formDone := false
  everAllowed := false
  envReady := false
  ticket := .none
  orphan := false
  policyEpoch := 0
  presentEpoch := 0
  earned := none
  sawImpression := false

def eligible? (s : State) : Bool :=
  (s.mode == .on) && (s.entitlement == .standard) && (s.consent == .allowed) && s.sdk && s.envReady

def trackingSettled? (s : State) : Bool :=
  (s.policy.tracking == .skip) || (s.att == .done)

def underCap (s : State) : Bool :=
  match s.policy.cap with
  | .unlimited => true
  | .limited n => decide (s.shows < n)

def dropInventory (s : State) : State :=
  if s.phase == .loading then
    { s with phase := .idle, ticket := .none, orphan := true }
  else if s.phase == .loaded then
    { s with phase := .idle }
  else
    s

def clearMarkers (s : State) : State :=
  if s.phase == .presenting then
    s
  else
    { s with earned := none, sawImpression := false }

inductive Event where
  | turnOff
  | turnOn
  | setAdFree
  | setStandard
  | beginGather
  | finishGather (result : GatherResult)
  | requestATT
  | resolveEnv
  | startSDK
  | load
  | loadSuccess
  | loadFail
  | orphanArrives
  | presentAd
  | earn (amount : Nat)
  | impression
  | dismiss (failed : Bool)
  | privacyRevoke
  deriving DecidableEq, Repr

def guardGather (s : State) : Bool :=
  (s.mode == .on) && (s.entitlement == .standard) && (s.policy.assumption == .required) &&
    (s.consent == .unresolved)

def guardATT (s : State) : Bool :=
  (s.mode == .on) && (s.entitlement == .standard) && (s.policy.tracking == .request) &&
    s.formDone && ((s.consent == .allowed) || (s.consent == .denied)) && (s.att == .idle)

def guardEnv (s : State) : Bool :=
  (s.mode == .on) && (s.entitlement == .standard) && (s.consent == .allowed) && s.formDone &&
    trackingSettled? s && (s.envReady == false)

def guardSDK (s : State) : Bool :=
  (s.mode == .on) && (s.entitlement == .standard) && (s.consent == .allowed) && s.formDone &&
    trackingSettled? s && s.envReady && (s.sdk == false)

def guardLoad (s : State) : Bool :=
  eligible? s && (s.phase == .idle) && (s.ticket == .none) && underCap s

def guardShow (s : State) : Bool :=
  eligible? s && (s.phase == .loaded) && underCap s

def spendsCap (s : State) (failed : Bool) : Bool :=
  (s.mode == .on) && (s.presentEpoch == s.policyEpoch) && (s.earned.isSome || !failed)

def step (s : State) : Event → State
  | .turnOff =>
    if s.mode == .on then
      clearMarkers
        { dropInventory s with
          mode := .off
          consent := .na
          formDone := false
          att := .idle
          envReady := false }
    else s
  | .turnOn =>
    if s.mode == .off then
      let dropped := dropInventory s
      let base : State :=
        { dropped with
          mode := .on
          policyEpoch := s.policyEpoch + 1
          shows := 0
          envReady := false
          att := .idle }
      if s.policy.assumption == .assumed then
        clearMarkers { base with consent := .allowed, formDone := true, everAllowed := true }
      else
        clearMarkers { base with consent := .unresolved, formDone := false }
    else s
  | .setAdFree =>
    if s.entitlement == .standard then
      clearMarkers { dropInventory s with entitlement := .adFree }
    else s
  | .setStandard =>
    if s.entitlement == .adFree then { s with entitlement := .standard } else s
  | .beginGather =>
    if guardGather s then { s with consent := .gathering } else s
  | .finishGather result =>
    if s.consent == .gathering && result == .allowed then
      clearMarkers { s with consent := .allowed, formDone := true, everAllowed := true }
    else if s.consent == .gathering && result == .denied then
      clearMarkers { s with consent := .denied, formDone := true }
    else if s.consent == .gathering && result == .failed then
      clearMarkers { s with consent := .unresolved }
    else s
  | .requestATT =>
    if guardATT s then { s with att := .done } else s
  | .resolveEnv =>
    if guardEnv s then { s with envReady := true } else s
  | .startSDK =>
    if guardSDK s then { s with sdk := true } else s
  | .load =>
    if guardLoad s then { s with phase := .loading, ticket := .live } else s
  | .loadSuccess =>
    if s.phase == .loading && s.ticket == .live then { s with phase := .loaded, ticket := .none } else s
  | .loadFail =>
    if s.phase == .loading && s.ticket == .live then
      clearMarkers { s with phase := .idle, ticket := .none }
    else s
  | .orphanArrives =>
    if s.orphan then { s with orphan := false } else s
  | .presentAd =>
    if guardShow s then
      { s with
        phase := .presenting
        presentEpoch := s.policyEpoch
        earned := none
        sawImpression := false }
    else s
  | .earn amount =>
    if s.phase == .presenting then { s with earned := some amount } else s
  | .impression =>
    if s.phase == .presenting then { s with sawImpression := true } else s
  | .dismiss failed =>
    if s.phase == .presenting then
      clearMarkers
        { s with
          phase := .idle
          presentEpoch := 0
          shows := if spendsCap s failed then s.shows + 1 else s.shows
          earned := none
          sawImpression := false }
    else s
  | .privacyRevoke =>
    if s.mode == .on && s.consent == .allowed then
      clearMarkers { dropInventory s with consent := .denied }
    else s

def run (s : State) : List Event → State
  | [] => s
  | e :: es => run (step s e) es

inductive NetCall where
  | none
  | gatherConsent
  | requestTracking
  | startSDK
  | load
  | present
  deriving DecidableEq, Repr

/-- A network call is recorded only when the guard passes. A refused event calls nothing. -/
def netCall (s : State) : Event → NetCall
  | .beginGather => if guardGather s then .gatherConsent else .none
  | .requestATT => if guardATT s then .requestTracking else .none
  | .startSDK => if guardSDK s then .startSDK else .none
  | .load => if guardLoad s then .load else .none
  | .presentAd => if guardShow s then .present else .none
  | _ => .none

inductive ShowEnd where
  | ignored
  | failed
  | completed
  | dismissed
  | rewarded (amount : Nat)
  deriving DecidableEq, Repr

/-- Reward overrides the close result, matching `GoogleAdapterDecisions.presentResult`. -/
def showEnd (s : State) (failed : Bool) : ShowEnd :=
  if s.phase == .presenting then
    match s.earned with
    | some amount => .rewarded amount
    | none =>
      if failed then .failed
      else if s.sawImpression then .completed
      else .dismissed
  else
    .ignored

structure Good (s : State) : Prop where
  offConsent : s.mode = .off → s.consent = .na
  offForm : s.mode = .off → s.formDone = false
  offAtt : s.mode = .off → s.att = .idle
  offEnv : s.mode = .off → s.envReady = false
  offPhase : s.mode = .off → s.phase ≠ .loading ∧ s.phase ≠ .loaded
  loadingEligible : s.phase = .loading → eligible? s = true
  loadedEligible : s.phase = .loaded → eligible? s = true
  adFreePhase : s.entitlement = .adFree → s.phase ≠ .loading ∧ s.phase ≠ .loaded
  ticketIff : s.ticket = .live ↔ s.phase = .loading
  freq : ∀ n, s.policy.cap = .limited n → s.shows ≤ n
  presentingUnder : ∀ n, s.policy.cap = .limited n → s.phase = .presenting → s.shows < n
  attForm : s.att = .done → s.formDone = true
  envTrack : s.envReady = true → trackingSettled? s = true
  sdkEver : s.sdk = true → s.everAllowed = true
  allowedEver : s.consent = .allowed → s.everAllowed = true
  allowedForm : s.consent = .allowed → s.formDone = true
  stale : s.orphan = true → s.ticket = .none ∨ s.phase = .loading
  revoked : s.consent = .denied ∨ s.consent = .na → s.phase ≠ .loading ∧ s.phase ≠ .loaded
  earnPhase : s.earned ≠ none → s.phase = .presenting
  impressionPhase : s.sawImpression = true → s.phase = .presenting

theorem good_init (p : Policy) : Good (init p) := by
  refine
    { offConsent := by simp [init]
      offForm := by simp [init]
      offAtt := by simp [init]
      offEnv := by simp [init]
      offPhase := by simp [init]
      loadingEligible := by intro h; simp [init] at h
      loadedEligible := by intro h; simp [init] at h
      adFreePhase := by simp [init]
      ticketIff := by simp [init]
      freq := by
        intro n hcap
        simp [init] at hcap
        cases h : p.cap <;> simp [h] at hcap <;> simp [init, h]
      presentingUnder := by
        intro _ _ hp
        simp [init] at hp
      attForm := by intro h; simp [init] at h
      envTrack := by intro h; simp [init] at h
      sdkEver := by intro h; simp [init] at h
      allowedEver := by intro h; simp [init] at h
      allowedForm := by intro h; simp [init] at h
      stale := by
        intro ho
        simp [init] at ho
      revoked := by simp [init]
      earnPhase := by intro h; simp [init] at h
      impressionPhase := by intro h; simp [init] at h }

private theorem eligible_bits (s : State) (h : eligible? s = true) :
    s.mode = .on ∧ s.entitlement = .standard ∧ s.consent = .allowed ∧ s.sdk = true ∧
      s.envReady = true := by
  simp [eligible?, Bool.and_eq_true] at h
  rcases h with ⟨⟨⟨⟨hmode, hent⟩, hcons⟩, hsdk⟩, henv⟩
  exact ⟨hmode, hent, hcons, hsdk, henv⟩

private theorem eligible_consent (s : State) (h : eligible? s = true) : s.consent = .allowed :=
  (eligible_bits s h).2.2.1

private theorem under_limited (s : State) (n : Nat) (hcap : s.policy.cap = .limited n) (h : underCap s = true) :
    s.shows < n := by
  simp [underCap, hcap, decide_eq_true_eq] at h
  exact h

theorem off_no_network (s : State) (e : Event) (h : s.mode = .off) : netCall s e = .none := by
  cases e <;> simp [netCall, guardGather, guardATT, guardEnv, guardSDK, guardLoad, guardShow, eligible?, h]

theorem adFree_no_network (s : State) (e : Event) (h : s.entitlement = .adFree) : netCall s e = .none := by
  cases e <;> simp [netCall, guardGather, guardATT, guardEnv, guardSDK, guardLoad, guardShow, eligible?, h]

theorem load_call_requires_allowed_consent (s : State) :
    netCall s .load = .load → s.consent = .allowed := by
  intro h
  by_cases hg : guardLoad s = true
  · simp [guardLoad, Bool.and_eq_true] at hg
    exact eligible_consent s hg.1.1.1
  · simp [netCall, hg] at h

theorem present_call_requires_allowed_consent (s : State) :
    netCall s .presentAd = .present → s.consent = .allowed := by
  intro h
  by_cases hg : guardShow s = true
  · simp [guardShow, Bool.and_eq_true] at hg
    exact eligible_consent s hg.1.1
  · simp [netCall, hg] at h

theorem sdk_call_requires_allowed_consent (s : State) :
    netCall s .startSDK = .startSDK → s.consent = .allowed := by
  intro h
  by_cases hg : guardSDK s = true
  · simp [guardSDK, Bool.and_eq_true] at hg
    exact hg.1.1.1.1.2
  · simp [netCall, hg] at h

theorem gather_call_requires_on_and_standard (s : State) :
    netCall s .beginGather = .gatherConsent → s.mode = .on ∧ s.entitlement = .standard := by
  intro h
  by_cases hg : guardGather s = true
  · simp [guardGather, Bool.and_eq_true] at hg
    exact ⟨hg.1.1.1, hg.1.1.2⟩
  · simp [netCall, hg] at h

theorem att_call_requires_form_done (s : State) :
    netCall s .requestATT = .requestTracking → s.formDone = true := by
  intro h
  by_cases hg : guardATT s = true
  · simp [guardATT, Bool.and_eq_true] at hg
    exact hg.1.1.2
  · simp [netCall, hg] at h

theorem step_policy (s : State) (e : Event) : (step s e).policy = s.policy := by
  cases e with
  | turnOff =>
    by_cases h : (s.mode == .on) = true
    · cases hp : s.phase <;> simp [step, h, hp, dropInventory, clearMarkers]
    · simp [step, h]
  | turnOn =>
    by_cases h : (s.mode == .off) = true
    · by_cases ha : (s.policy.assumption == .assumed) = true <;>
        cases hp : s.phase <;> simp [step, h, ha, hp, dropInventory, clearMarkers]
    · simp [step, h]
  | setAdFree =>
    by_cases h : (s.entitlement == .standard) = true
    · cases hp : s.phase <;> simp [step, h, hp, dropInventory, clearMarkers]
    · simp [step, h]
  | setStandard =>
    by_cases h : (s.entitlement == .adFree) = true <;> simp [step, h]
  | beginGather =>
    by_cases h : guardGather s = true <;> simp [step, h]
  | finishGather result =>
    cases result with
    | allowed =>
      by_cases h : (s.consent == .gathering) = true
      · cases hp : s.phase <;> simp [step, h, hp, clearMarkers]
      · simp [step, h]
    | denied =>
      by_cases h : (s.consent == .gathering) = true
      · cases hp : s.phase <;> simp [step, h, hp, clearMarkers]
      · simp [step, h]
    | failed =>
      by_cases h : (s.consent == .gathering) = true
      · cases hp : s.phase <;> simp [step, h, hp, clearMarkers]
      · simp [step, h]
  | requestATT =>
    by_cases h : guardATT s = true <;> simp [step, h]
  | resolveEnv =>
    by_cases h : guardEnv s = true <;> simp [step, h]
  | startSDK =>
    by_cases h : guardSDK s = true <;> simp [step, h]
  | load =>
    by_cases h : guardLoad s = true <;> simp [step, h]
  | loadSuccess =>
    by_cases h : ((s.phase == .loading) && (s.ticket == .live)) = true <;> simp [step, h]
  | loadFail =>
    by_cases h : ((s.phase == .loading) && (s.ticket == .live)) = true <;> simp [step, h, clearMarkers]
  | orphanArrives =>
    by_cases h : s.orphan = true <;> simp [step, h]
  | presentAd =>
    by_cases h : guardShow s = true <;> simp [step, h]
  | earn _ =>
    by_cases h : (s.phase == .presenting) = true <;> simp [step, h]
  | impression =>
    by_cases h : (s.phase == .presenting) = true <;> simp [step, h]
  | dismiss failed =>
    by_cases h : (s.phase == .presenting) = true <;> simp [step, h, clearMarkers]
  | privacyRevoke =>
    by_cases h : ((s.mode == .on) && (s.consent == .allowed)) = true
    · cases hp : s.phase <;> simp [step, h, hp, dropInventory, clearMarkers]
    · simp [step, h]

theorem start_sdk_does_not_grant_consent (s : State) :
    (step s .startSDK).everAllowed = s.everAllowed := by
  cases hg : guardSDK s <;> simp [step, hg]

theorem orphan_does_not_change_inventory (s : State) :
    (step s .orphanArrives).phase = s.phase ∧
      (step s .orphanArrives).shows = s.shows ∧
      (step s .orphanArrives).ticket = s.ticket := by
  cases ho : s.orphan <;> simp [step, ho]

theorem reward_only_after_earn (s : State) (failed : Bool) (amount : Nat) :
    showEnd s failed = .rewarded amount → s.earned = some amount := by
  intro h
  unfold showEnd at h
  split at h
  · split at h
    · cases h
      assumption
    · split at h <;> (try split at h) <;> cases h
  · cases h

theorem earn_ignored_unless_presenting (s : State) (amount : Nat) (h : s.phase ≠ .presenting) :
    step s (.earn amount) = s := by
  simp [step, h]

def freqOk (s : State) : Prop :=
  match s.policy.cap with
  | .unlimited => True
  | .limited n => s.shows ≤ n ∧ (s.phase = .presenting → s.shows < n)

theorem freqOk_init (p : Policy) : freqOk (init p) := by
  cases h : p.cap with
  | unlimited => simp [freqOk, init, h]
  | limited _ => simp [freqOk, init, h]

private theorem freq_bits (s : State) (n : Nat) (hcap : s.policy.cap = .limited n) (h : freqOk s) :
    s.shows ≤ n ∧ (s.phase = .presenting → s.shows < n) := by
  simpa [freqOk, hcap] using h

theorem freqOk_step (s : State) (e : Event) (h : freqOk s) : freqOk (step s e) := by
  cases hcap : s.policy.cap with
  | unlimited => simp [freqOk, step_policy s e, hcap]
  | limited n =>
    obtain ⟨hle, hpres⟩ := freq_bits s n hcap h
    have hc : (step s e).policy.cap = .limited n := by simpa [step_policy s e, hcap]
    cases e with
    | turnOn =>
      by_cases hm : (s.mode == .off) = true
      · by_cases ha : (s.policy.assumption == .assumed) = true
        · cases hp : s.phase with
          | presenting =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
            exact Nat.succ_le_of_lt (Nat.lt_of_le_of_lt (Nat.zero_le s.shows) (hpres hp))
          | idle =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
          | loading =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
          | loaded =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
        · cases hp : s.phase with
          | presenting =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
            exact Nat.succ_le_of_lt (Nat.lt_of_le_of_lt (Nat.zero_le s.shows) (hpres hp))
          | idle =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
          | loading =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
          | loaded =>
            simp [step, hm, ha, hp, freqOk, hc, hcap, hcap, dropInventory, clearMarkers]
      · have hs : step s .turnOn = s := by simp [step, hm]
        rw [hs]
        simp [freqOk, hcap]
        exact ⟨hle, hpres⟩
    | dismiss failed =>
      by_cases hp : (s.phase == .presenting) = true
      · have hphase : s.phase = .presenting := by simpa using hp
        by_cases hsp : spendsCap s failed = true
        · simp [step, hp, hsp, freqOk, hc, hcap, clearMarkers]
          exact Nat.succ_le_of_lt (hpres hphase)
        · simp [step, hp, hsp, freqOk, hc, hcap, clearMarkers, hle]
      · simp only [step, hp]
        simp [freqOk, hcap]
        exact ⟨hle, hpres⟩
    | presentAd =>
      by_cases hg : guardShow s = true
      · simp [step, hg, freqOk, hc, hcap]
        exact ⟨hle, under_limited s n hcap (by
          unfold guardShow at hg
          simp [Bool.and_eq_true] at hg
          exact hg.2)⟩
      · simp only [step, hg]
        simp [freqOk, hcap]
        exact ⟨hle, hpres⟩
    | turnOff =>
      by_cases hm : (s.mode == .on) = true
      · cases hp : s.phase with
        | presenting =>
          simp [step, hm, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact ⟨hle, hpres hp⟩
        | idle =>
          simp [step, hm, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
        | loading =>
          simp [step, hm, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
        | loaded =>
          simp [step, hm, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
      · simp [step, hm, freqOk, hcap]
        exact ⟨hle, hpres⟩
    | setAdFree =>
      by_cases he : (s.entitlement == .standard) = true
      · cases hp : s.phase with
        | presenting =>
          simp [step, he, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact ⟨hle, hpres hp⟩
        | idle =>
          simp [step, he, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
        | loading =>
          simp [step, he, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
        | loaded =>
          simp [step, he, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
      · simp [step, he, freqOk, hcap]
        exact ⟨hle, hpres⟩
    | privacyRevoke =>
      by_cases hg : ((s.mode == .on) && (s.consent == .allowed)) = true
      · cases hp : s.phase with
        | presenting =>
          simp [step, hg, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact ⟨hle, hpres hp⟩
        | idle =>
          simp [step, hg, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
        | loading =>
          simp [step, hg, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
        | loaded =>
          simp [step, hg, hp, freqOk, hc, hcap, dropInventory, clearMarkers]
          exact hle
      · simp [step, hg, freqOk, hcap]
        exact ⟨hle, hpres⟩
    | setStandard =>
      by_cases he : (s.entitlement == .adFree) = true <;> simp [step, he, freqOk, hc, hcap, hle] <;> exact hpres
    | beginGather =>
      by_cases hg : guardGather s = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | finishGather result =>
      cases result <;> by_cases h : (s.consent == .gathering) = true <;> cases hp : s.phase with
      | presenting =>
        simp [step, h, hp, freqOk, hcap, clearMarkers]
        exact ⟨hle, hpres hp⟩
      | idle =>
        simp [step, h, hp, freqOk, hcap, clearMarkers]
        exact hle
      | loading =>
        simp [step, h, hp, freqOk, hcap, clearMarkers]
        exact hle
      | loaded =>
        simp [step, h, hp, freqOk, hcap, clearMarkers]
        exact hle
    | requestATT =>
      by_cases hg : guardATT s = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | resolveEnv =>
      by_cases hg : guardEnv s = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | startSDK =>
      by_cases hg : guardSDK s = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | load =>
      by_cases hg : guardLoad s = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | loadSuccess =>
      by_cases hg : ((s.phase == .loading) && (s.ticket == .live)) = true <;>
        simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | loadFail =>
      by_cases hg : ((s.phase == .loading) && (s.ticket == .live)) = true <;>
        simp [step, hg, freqOk, hc, hcap, clearMarkers, hle] <;> exact hpres
    | orphanArrives =>
      by_cases hg : s.orphan = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | earn _ =>
      by_cases hg : (s.phase == .presenting) = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres
    | impression =>
      by_cases hg : (s.phase == .presenting) = true <;> simp [step, hg, freqOk, hc, hcap, hle] <;> exact hpres

theorem freqOk_from (s : State) (events : List Event) (h : freqOk s) : freqOk (run s events) := by
  induction events generalizing s with
  | nil => simpa [run] using h
  | cons e es ih => exact ih (step s e) (freqOk_step s e h)

theorem freqOk_run (p : Policy) (events : List Event) : freqOk (run (init p) events) :=
  freqOk_from (init p) events (freqOk_init p)

theorem run_policy (s : State) (events : List Event) : (run s events).policy = s.policy := by
  induction events generalizing s with
  | nil => simp [run]
  | cons e es ih => simpa [run, step_policy s e] using ih (step s e)

/-- INV-FREQUENCY. A finite cap is never exceeded, for a list of any length. -/
theorem frequency_never_exceeded (p : Policy) (n : Nat) (events : List Event)
    (hcap : p.cap = .limited n) : (run (init p) events).shows ≤ n := by
  have hrun := freqOk_run p events
  have hpol : (run (init p) events).policy = p := by
    simpa [init] using run_policy (init p) events
  have hcap' : (run (init p) events).policy.cap = .limited n := by
    rw [hpol, hcap]
  exact (freq_bits _ n hcap' hrun).1

end AdDecision
