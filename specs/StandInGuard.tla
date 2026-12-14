------------------------------ MODULE StandInGuard ------------------------------
(***************************************************************************)
(* The test stand-in may show its screen only for a debug build that was  *)
(* explicitly armed, and only after the serving environment resolved to   *)
(* test. A release build cannot arm it. Production resolution cannot show *)
(* the stand-in screen. See INV-STAND-IN-NOT-IN-PRODUCTION.               *)
(***************************************************************************)

VARIABLES release, armed, env, inventory, showing

vars == <<release, armed, env, inventory, showing>>

Init ==
  /\ release \in {TRUE, FALSE}
  /\ armed = FALSE
  /\ env = "unset"
  /\ inventory = "none"
  /\ showing = FALSE

Arm ==
  /\ ~release
  /\ ~armed
  /\ armed' = TRUE
  /\ UNCHANGED <<release, env, inventory, showing>>

ResolveTest ==
  /\ armed
  /\ env = "unset"
  /\ env' = "test"
  /\ UNCHANGED <<release, armed, inventory, showing>>

ResolveProduction ==
  /\ ~armed
  /\ env = "unset"
  /\ env' = "production"
  /\ UNCHANGED <<release, armed, inventory, showing>>

Load ==
  /\ ~release
  /\ armed
  /\ env = "test"
  /\ inventory = "none"
  /\ inventory' = "loaded"
  /\ UNCHANGED <<release, armed, env, showing>>

ShowUI ==
  /\ ~release
  /\ armed
  /\ env = "test"
  /\ inventory = "loaded"
  /\ showing' = TRUE
  /\ inventory' = "none"
  /\ UNCHANGED <<release, armed, env>>

Next ==
  \/ Arm
  \/ ResolveTest
  \/ ResolveProduction
  \/ Load
  \/ ShowUI

Spec == Init /\ [][Next]_vars

\* INV-STAND-IN-NOT-IN-PRODUCTION
InvStandInNotInProduction ==
  showing => (armed /\ ~release /\ env = "test")

InvLoadedOnlyForArmedTest ==
  inventory = "loaded" => (armed /\ ~release /\ env = "test")

\* Editing ShowUI so that it no longer requires a debug (non-release) armed test
\* environment makes this fail, even if the action and the invariant are changed
\* apart from each other.
ShowRequiresArmedTest ==
  [][ShowUI => (~release /\ armed /\ env = "test")]_vars

=============================================================================
