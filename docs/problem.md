# 何が困っているか

広告の出し方を、アプリごとに Google の SDK へ直接書いてしまうと、テストが難しく、次のアプリへ持っていくときも同じコードを貼り直すことになる。同意の画面、追跡の確認、広告を外した購入、回数の上限が、呼び出しのあいだに散らばる。

このライブラリが引き受けるのは、**出してよいかを先に決める**ことである。決まったときだけ、有効なときだけ、SDK を呼ぶ。最初は広告を切った状態で作る。画面の自動テストでは、Google の代わりに決まりきった代用品を出す。同意、追跡の確認、広告なしの購入、回数の上限は、一か所の判断にまとめる。

このライブラリが引き受けないものもある。広告が実際に埋まる率、Google の SDK が中で何をするか、メディエーション（他社の広告をつなぐ処理）は、ここでは保証しない。メディエーションの初期化は、起動時にこちらから止めている。

判断そのものは、ありえる操作の列がどれだけ長くても守られることを、Lean で証明してある。読み方は [proofs-ja.md](proofs-ja.md)。Lean が証明しているのはそのモデルである。Swift の実装と結びついているのは、いままでどおりのテストである。

# The problem

Ad code written straight against Google's SDK is hard to test, and it gets copied into the next app. Consent, the tracking prompt, an ad-free purchase, and a frequency cap end up scattered around the call sites.

This library decides whether an ad may be requested or shown, and calls the SDK only after that decision, and only when ads are switched on. A new session starts off. End-to-end tests can use a stand-in instead of Google. Consent, tracking, the ad-free purchase, and the frequency cap live in that one decision.

It does not guarantee fill rate, what the Google SDK does internally, or mediation. Startup turns mediation-adapter initialization off.

The decision rules are proved in Lean for event lists of any length. The everyday reading is [proofs-ja.md](proofs-ja.md). Lean proves the model. The Swift tests are what tie that model to the implementation.
