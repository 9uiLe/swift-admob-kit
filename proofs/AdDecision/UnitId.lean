/-
Production unit ids are chosen only for a distributed observation.
Xcode and unknown observations use the demo id. A test policy always does.
This is `AdUnitResolution` in AdMobKitCore, not the Google SDK.
-/

namespace AdDecision

inductive Observation where
  | production
  | sandbox
  | xcode
  | unknown
  deriving DecidableEq, Repr

inductive EnvPolicy where
  | automatic
  | test
  deriving DecidableEq, Repr

inductive ServingEnv where
  | test
  | production
  deriving DecidableEq, Repr

inductive ChosenUnit where
  | demo
  | hostProduction
  deriving DecidableEq, Repr

def resolveServing (policy : EnvPolicy) (observation : Observation) : ServingEnv :=
  match policy with
  | .test => .test
  | .automatic =>
    match observation with
    | .production | .sandbox => .production
    | .xcode | .unknown => .test

/-- `none` is an invalid production id. A test environment always yields the demo id. -/
def chooseUnit (env : ServingEnv) (hostIdValid : Bool) : Option ChosenUnit :=
  match env with
  | .test => some .demo
  | .production => if hostIdValid then some .hostProduction else none

theorem test_policy_uses_demo (observation : Observation) (hostIdValid : Bool) :
    chooseUnit (resolveServing .test observation) hostIdValid = some .demo := by
  cases observation <;> rfl

theorem unknown_uses_demo (hostIdValid : Bool) :
    chooseUnit (resolveServing .automatic .unknown) hostIdValid = some .demo := by
  rfl

theorem xcode_uses_demo (hostIdValid : Bool) :
    chooseUnit (resolveServing .automatic .xcode) hostIdValid = some .demo := by
  rfl

theorem host_unit_only_for_distributed_observation
    (policy : EnvPolicy) (observation : Observation) (hostIdValid : Bool) :
    chooseUnit (resolveServing policy observation) hostIdValid = some .hostProduction →
      policy = .automatic ∧ (observation = .production ∨ observation = .sandbox) ∧
        hostIdValid = true := by
  cases policy <;> cases observation <;> cases hostIdValid <;> simp [resolveServing, chooseUnit]

end AdDecision
