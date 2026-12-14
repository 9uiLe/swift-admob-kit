# Lean の証明を、数式なしで読む

`proofs/` は Lean 4 だけのプロジェクトです。追加の数学ライブラリは使っていません。`sorry` も `admit` も `axiom` も書いていません。CI の `lean-proofs` がビルドし、その3語がないかも検索します。

ここで証明しているのは、Swift のソースそのものではありません。広告を出すかどうかの判断を、操作の列として書き直したモデルです。操作の列の長さに上限はありません。Swift の `AdServingState` と `AdSession` のテストが、実装がそのモデルと同じ規則で動くことを見ています。どちらか一方だけ直すと、もう一方が落ちます。

ローカルでは、Lean 4.36 を入れたうえで `cd proofs && lake build` です。

## 広告を切っているとき、購入で広告を外しているとき

`off_no_network` と `adFree_no_network`。

広告がオフのとき、または広告なしの購入のとき、同意の取得も、追跡の確認も、SDK の起動も、読み込みも、全画面の表示も頼みません。どの状態からでも、次の操作が何でも、です。

対応: `INV-OFF-NO-SERVE`、`INV-ADFREE-NO-INVENTORY`、`INV-PORT-OBEYS-DECISION`。Swift は `AdSessionSpyTests`。

## 同意が「出してよい」になる前に、広告を頼まない

`load_call_requires_allowed_consent`、`present_call_requires_allowed_consent`、`sdk_call_requires_allowed_consent`。

読み込み、全画面の表示、SDK の起動を実際に頼むのは、同意が allowed のときだけです。`gather_call_requires_on_and_standard` は、同意の画面を出すのも、広告がオンで、広告なし購入ではないときだけです。`att_call_requires_form_done` は、追跡の確認は同意の手続きが終わったあとだけです。`start_sdk_does_not_grant_consent` は、SDK を起動しただけでは「同意した」ことにしません。

対応: `INV-CONSENT-BEFORE-REQUEST`、`INV-SDK-AFTER-CONSENT`、`INV-ATT-AFTER-CONSENT`、`INV-PREPARE-OFF-IS-NOP`。Swift は `AdSessionSpyTests` と `AdServingStateTests`。

## 回数の上限

`frequency_never_exceeded`。

上限が n 回なら、最初のオフ状態からどんな操作を何回重ねても、成功した全画面の回数は n を超えません。上限なしの方針には、この定理は使いません。失敗した表示は回数に入れません。古いオン期間で始まった表示は、いったんオフにしてからオンにし直した回数には入りません。

対応: `INV-FREQUENCY`、`INV-FAIL-DOES-NOT-SPEND-CAP`。Swift は `AdServingStateTests` の回数のテスト。

## 古い読み込みの返事

`orphan_does_not_change_inventory`。

捨てた読み込みの返事が後から来ても、いまの段階と回数と、受け付けるチケットは変わりません。

対応: `INV-STALE-LOAD`。Swift は `testStaleLoadCannotFillInventory`。

## 報酬

`reward_only_after_earn` と `earn_ignored_unless_presenting`。

報酬が付く結果になるのは、表示のあいだに Earn が記録されたときだけです。表示中でないときに Earn を送っても、状態は変わりません。

対応: Swift の `GoogleAdapterDecisions.presentResult`。TLA+ のモデルには報酬の上書きがなく、Lean 側で足しています。

## 本番の広告ユニット ID

`host_unit_only_for_distributed_observation`、`unknown_uses_demo`、`xcode_uses_demo`、`test_policy_uses_demo`。

アプリが置いた本番の ID を選ぶのは、配信の観測が App Store か TestFlight（sandbox）のときだけです。Xcode と、分からない観測は、Google のデモ ID です。テスト方針なら、観測が何でもデモ ID です。TestFlight は本番 ID を使う、というのがこの契約です。

対応: `INV-UNKNOWN-ENV-IS-TEST`。Swift は `AdUnitResolutionTests`。

## テスト用の代用品を、本番に出さない

`showing_only_when_armed_debug_test`、`loaded_only_when_armed_debug_test`、`show_step_requires_armed_debug_test`、`allowsStandInUI_implies`、`production_unit_never_allows_stand_in_ui`。

代用品の画面が出るのは、リリースビルドではなく、明示的に有効にし、配信がテストに解決したときだけです。画面がまだ出ていない状態から表示へ進む操作も、同じ条件がないと進みません。本番のユニット ID はデモ ID ではないので、代用品の UI を許可しません。

対応: `INV-STAND-IN-NOT-IN-PRODUCTION`。Swift は `StandInGuardTests`。TLA+ は `specs/StandInGuard.tla`。

## モデルと実装のすき間

Lean は、上のモデルに対して「どの長さの操作列でも規則が破れない」ことを証明します。Swift のコンパイラは Lean の証明を読みません。実装がモデルとずれていないかは、`Tests/AdMobKitCoreTests` と TLC（`specs/AdServing.tla`、`specs/StandInGuard.tla`）が見ます。三つが別々にあるので、一つだけ弱めても、ほかが失敗します。
