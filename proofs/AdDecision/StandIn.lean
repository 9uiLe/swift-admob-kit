/-
Stand-in screen. Mirrors `specs/StandInGuard.tla` and `StandInGuard.allowsStandInUI`.
A release build cannot arm the stand-in. Production resolution cannot show it.
-/

namespace AdDecision

inductive StandEnv where
  | unset
  | test
  | production
  deriving DecidableEq, Repr

structure StandState where
  release : Bool
  armed : Bool
  env : StandEnv
  loaded : Bool
  showing : Bool
  deriving DecidableEq, Repr

def standInit (release : Bool) : StandState where
  release := release
  armed := false
  env := .unset
  loaded := false
  showing := false

inductive StandEvent where
  | arm
  | resolveTest
  | resolveProduction
  | load
  | showUI
  deriving DecidableEq, Repr

def standStep (s : StandState) : StandEvent → StandState
  | .arm =>
    if !s.release && !s.armed then { s with armed := true } else s
  | .resolveTest =>
    if s.armed && s.env == .unset then { s with env := .test } else s
  | .resolveProduction =>
    if !s.armed && s.env == .unset then { s with env := .production } else s
  | .load =>
    if !s.release && s.armed && s.env == .test && !s.loaded then { s with loaded := true } else s
  | .showUI =>
    if !s.release && s.armed && s.env == .test && s.loaded then
      { s with showing := true, loaded := false }
    else s

def standRun (s : StandState) : List StandEvent → StandState
  | [] => s
  | e :: es => standRun (standStep s e) es

structure StandGood (s : StandState) : Prop where
  showing : s.showing = true → s.armed = true ∧ s.release = false ∧ s.env = .test
  loaded : s.loaded = true → s.armed = true ∧ s.release = false ∧ s.env = .test

theorem standGood_init (release : Bool) : StandGood (standInit release) := by
  refine ⟨?_, ?_⟩
  · intro h; simp [standInit] at h
  · intro h; simp [standInit] at h

private theorem no_show_if_unarmed (s : StandState) (h : StandGood s)
    (hs : s.showing = true) (ha : s.armed = false) : False := by
  have harmed : s.armed = true := (h.showing hs).1
  exact Bool.noConfusion (harmed.symm.trans ha)

private theorem no_load_if_unarmed (s : StandState) (h : StandGood s)
    (hl : s.loaded = true) (ha : s.armed = false) : False := by
  have harmed : s.armed = true := (h.loaded hl).1
  exact Bool.noConfusion (harmed.symm.trans ha)

private theorem standGood_step (s : StandState) (e : StandEvent) (h : StandGood s) :
    StandGood (standStep s e) := by
  cases hr : s.release <;> cases ha : s.armed <;> cases he : s.env <;>
    cases hl : s.loaded <;> cases hs : s.showing <;> cases e <;>
    simp [standStep, hr, ha, he, hl, hs, StandGood] at h ⊢ <;>
    (try exact h) <;>
    (try (constructor <;> intro hx <;> simp_all))
  all_goals (try exact no_show_if_unarmed s h hs ha)
  all_goals (try exact no_load_if_unarmed s h hl ha)
  all_goals (try (have := h.showing hs; simp_all))
  all_goals (try (have := h.loaded hl; simp_all))
  all_goals (try (cases (h.showing hs).1; cases ha))
  all_goals (try (cases (h.loaded hl).1; cases ha))

theorem standGood_from (s : StandState) (events : List StandEvent) (h : StandGood s) :
    StandGood (standRun s events) := by
  induction events generalizing s with
  | nil => simpa [standRun] using h
  | cons e es ih => exact ih (standStep s e) (standGood_step s e h)

theorem standGood_run (release : Bool) (events : List StandEvent) :
    StandGood (standRun (standInit release) events) :=
  standGood_from (standInit release) events (standGood_init release)

/-- INV-STAND-IN-NOT-IN-PRODUCTION. Any sequence, including an empty one. -/
theorem showing_only_when_armed_debug_test (release : Bool) (events : List StandEvent) :
    let s := standRun (standInit release) events
    s.showing = true → s.armed = true ∧ s.release = false ∧ s.env = .test :=
  (standGood_run release events).showing

theorem loaded_only_when_armed_debug_test (release : Bool) (events : List StandEvent) :
    let s := standRun (standInit release) events
    s.loaded = true → s.armed = true ∧ s.release = false ∧ s.env = .test :=
  (standGood_run release events).loaded

/-- The show transition itself refuses a release build, an unarmed process, and a non-test env. -/
theorem show_step_requires_armed_debug_test (s : StandState) :
    s.showing = false → (standStep s .showUI).showing = true →
      s.release = false ∧ s.armed = true ∧ s.env = .test := by
  intro h0 hs
  by_cases hg : (!s.release && s.armed && s.env == .test && s.loaded) = true
  · simp [Bool.and_eq_true, beq_iff_eq] at hg
    exact ⟨by simpa using hg.1.1.1, by simpa using hg.1.1.2, by simpa using hg.1.2⟩
  · simp [standStep, hg] at hs
    exact absurd hs (by simpa using h0)

/-- Pure UI gate used by Swift `StandInGuard.allowsStandInUI`. A production id is not a demo id. -/
def allowsStandInUI (debugBuild armed isDemoUnit : Bool) : Bool :=
  debugBuild && armed && isDemoUnit

theorem allowsStandInUI_implies (debugBuild armed isDemoUnit : Bool) :
    allowsStandInUI debugBuild armed isDemoUnit = true →
      debugBuild = true ∧ armed = true ∧ isDemoUnit = true := by
  intro h
  simp [allowsStandInUI, Bool.and_eq_true] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

theorem production_unit_never_allows_stand_in_ui (debugBuild armed : Bool) :
    allowsStandInUI debugBuild armed false = false := by
  simp [allowsStandInUI]

end AdDecision
