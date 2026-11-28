# #93 USI 将棋 GUI — Phase 1 仕様と案

> **承認済みの決定（2026-11-28、オーナー承認）：** 案 B（Mac はローカル USI を `Process` で起動、iPhone・iPad は自宅の JSON API に WSS 接続）。スタックは SwiftUI ＋ Swift Package（`temple-t -t swiftui -f ios` 起点、Supported Destinations にネイティブ Mac を追加）。owner は `takumi3488`、公開（public）。配布は iPhone・iPad が内部 TestFlight、Mac は本人用 Xcode ビルド。完了条件は §7。以下の本文は承認前の提案のまま残しており、§5 の owner・可視性の推奨（`smartcrabai`・非公開）はこの決定で置き換わる。

**推奨：Mac では手元の USI エンジンを直接起動し、iPhone・iPad では自宅の同じエンジン設定を JSON API 経由で使う。** 盤・棋譜は端末内で動き、サーバーは思考だけを担当。目玉は **iPad の盤と棋譜を並べた研究画面から、自分で選んだエンジンの候補手を見比べられること**。Mac の既存 GUI より多機能にすること、iPad に AI を内蔵すること自体は狙わない。

## 1. 原典・既存製品

- [Notion 本票](https://app.notion.com/p/321860d3a61380e2a5e5e0b934794638)：ジャンル「アプリ」、本文・メモ・リンクは空。decapod `523e3046-f2f7-4f9f-aa1a-a5c546ed3ae7` も Notion リンクと属性のみ。下記は仕様の提案。タスク状態は変更していない。
- 関連の [USI → JSON API の Notion](https://app.notion.com/p/321860d3a61380bd92c6fe54ed413a68) も本文なし。依頼記載の `f2638e7a`（Ready）は参照できた decapod ボード一覧には現れず、状態・既存 API は未確認。既成の API を前提にせず、GUI と API 側の受入を同じ通信契約で合わせる。
- [`takumi3488-private/shogi-schedule`](https://github.com/takumi3488-private/shogi-schedule) は README と `src` 一覧を確認。日本将棋連盟の対局予定を取得し `ical2s3grpc` に送る Rust プロジェクト。**日程通知であって、USI・棋譜・盤面操作の基盤ではない**。依存・同居させない。

| 既存製品 | できること | この案との違い |
|---|---|---|
| [ShogiGUI](https://shogigui.siganus.com/) | Windows、外部 USI、複数エンジン検討、評価値グラフ、棋譜 | 比較対象。Apple 端末の運用は対象外 |
| [将棋所／将棋所Mac](https://shogidokoro2.stars.ne.jp/mac/download.html) | Windows／Mac、ローカル USI、対局・棋譜解析 | Mac で外部 USI は既にできる。iPad 対応ではない |
| [ShogiHome（旧 Electron 将棋）](https://sunfish-shogi.github.io/shogihome/index.html) | Windows／Mac／Linux の Electron 版で外部 USI、スマホ・タブレットのブラウザ版で WASM エンジン。対局・検討・棋譜 | 最も近い。デスクトップでは [SSH ラッパーで遠隔 USI](https://bogamp.hatenablog.com/entry/2025/10/02/070204#4-%E3%82%A8%E3%83%B3%E3%82%B8%E3%83%B3%E3%82%92%E5%88%A5%E3%82%B5%E3%83%BC%E3%83%90%E3%81%A7%E5%8B%95%E3%81%8B%E3%81%99) も可能。差は **iPad ネイティブの画面で自前のエンジンを選べる**こと |
| [ShogiBoardQ](https://hnakada123.github.io/ShogiBoardQ/guide/) | Qt デスクトップ GUI、Mac 対応。外部 USI、複数候補、全局解析 | Mac ネイティブだけでは差にならない |
| [きふみAI](https://kifumiai.com/)／[ぴよ将棋](https://www.studiok-i.net/ios/piyo_shogi.html) | iPhone・iPad の対局／解析。きふみAI はやねうら王＋水匠5の端末内解析。ぴよ将棋は独自の AI・棋譜解析 | 端末内 AI や評価値グラフは既にある。任意の外部 USI の登録機能は確認できず |
| [棋神アナリティクス](https://kishin-analytics.heroz.jp/lp) | ブラウザのクラウド解析、ウォーズ連携 | 自前のエンジン・設定・データ保存先ではない |

[INFERENCE] 調べた範囲では iPad ネイティブ＋自前の遠隔 USI が差になる。自宅サーバーを持たない利用者には導入負担の方が大きい。オーナーが既成エンジンでのオフライン解析だけを求めるなら、新規開発よりきふみAI／ShogiHome を選ぶ。

## 2. エンジン配置・連携

| 案 | Mac | iPhone・iPad | 判断 |
|---|---|---|---|
| **B：外部 USI ＋自宅 JSON API** | `Foundation.Process` ＋標準入出力。必要なら遠隔にも接続 | `URLSessionWebSocketTask` ＋認証付き WSS で自宅 Mac／サーバーに接続 | **推奨**。強さ・評価関数を選べる。アプリにエンジンを含めない。API の稼働と回線が必要 |
| A：静的ライブラリ | 直接起動または同梱 | C++ を署名済みアプリに組み込み、専用スレッドとキューで USI 相当の入出力 | オフライン思考必須なら代案。iOS 移植・メモリ／発熱・GPL と評価関数の配布権が別途必要 |
| C：思考なし | ローカル USI | 棋譜の閲覧・入力と保存済み検討結果の表示のみ | サーバーなしを優先する場合の代案。iPad での候補手比較・エンジン対局はできない |

**実装境界案。** Swift の対局・時計・棋譜を GUI 側で共有。Mac は `executableURL` と作業ディレクトリを明示し、シェルを介さず起動。stdout を改行で分割し、stderr は診断として別に非同期で読み取る。実行ファイル・定跡・重みは利用者が自分で入手・配置。既定で実行ファイルをダウンロードしたり、Gatekeeper を解除したりしない。

**JSON API 契約案（`f2638e7a` と合意する項目）。** `GET /v1/engines` でサーバー管理のプロファイル ID を列挙。WSS `/v1/engine-sessions/{profileID}` で接続ごとに 1 プロセスと USI 状態を所有。準備、オプション適用、対局開始、探索、停止、先読み一致、終了を型付き JSON にする。探索要求は `searchID`・初期 SFEN／平手・初手からの全手順・モード・時計、イベントは `searchID` 付き `info`／`bestmove`／エラー。`stop` も同じ接続で送る。サーバーは一探索ずつ直列化し、終了イベントを落とさず、途中の `info` は候補ごとに間引ける。切断・リース切れでプロセスを終了。接続の世代を変えて再接続し、古いイベントを受理しない。端末の棋譜はリモートに永続保存しない。エンジン登録・パス・実行引数／ファイル系オプションはサーバー管理、クライアントから任意コマンドやパスを通さない。CPU・メモリと同時接続数に上限、認証トークンは Keychain。TLS 検証を省略せず、公開の無認証ポートを置かない。LAN に直結する場合は [`NSLocalNetworkUsageDescription`](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)。自動発見と対人 CSA サーバー接続は対象外。

## 3. 画面・操作・棋譜の仕様案

| 面 | 内容 |
|---|---|
| 棋譜棚 | ローカル棋譜の一覧・検索・読み込み。落としたファイルや OS の「このアプリで開く」から受け取る。壊れたファイルはファイル名・行／手数・理由を欄内に表示し、他の棋譜は開ける |
| 対局 | 盤＋駒台、手番、時計、手順、接続状態。開始欄で先後・人間同士／人間対エンジン・持ち時間と秒読み・エンジンを選ぶ。投了・中断は盤外の欄で確認し、全体を覆わない。途中を閲覧しても対局局面は変えない。「対局へ戻る」で最新手へ |
| 検討 | 選択局面を `go infinite`。候補順位・評価値・詰み・探索深さ・読み筋。候補を選ぶとプレビューし、「変化として追加」で棋譜の別枝にする。選択局面変更で旧探索を停止し、新局面で再開。評価グラフは取得済みの本譜局面だけ描画し、未評価は空欄、詰みは別マーク |
| エンジン設定 | プロファイルごとに起動先・`id name`／`id author`・状態。`option` の `check/spin/combo/button/string/filename` を宣言型で表示。`spin` の範囲、`combo` の候補を反映。`USI_Hash`／`USI_Ponder`、宣言された `Threads`／`MultiPV` など。`button` は `value` なし。対局・探索中の編集は下書き、次の準備で `setoption` → `isready` → `readyok`。遠隔のファイル項目は管理側で設定 |

- **盤・駒：** 駒／持ち駒をタップして着手可能升を表示、移動先をタップ。ドラッグは同じ入力経路の任意操作。不合法手（二歩・打ち歩詰め・自玉放置など）は指さず理由を欄内表示。成りが任意なら盤脇に「成る／成らない」、強制成りは自動、`Esc` または別の駒の選択で取り消し。盤反転は表示のみ。直前手・選択・王手は色だけで区別せず、VoiceOver で座標・駒種・状態を読める。
- **レイアウト：** iPhone は盤を優先し、下に手順・検討の切り替え。iPad の幅がある時は棋譜棚／盤・駒台／棋譜と候補手を並べ、Split View や縦で狭くなれば棋譜棚・検討欄を出し分ける。Mac はリサイズ可能なサイドバーとインスペクタ、メニューコマンド、ファイルドロップ。共通の主役は盤と駒台。通信失敗・設定・棋譜の読込失敗に blocker modal を出さない。OS の権限要求や Files の共有 UI はアプリ独自のダイアログとは別。
- **Apple Pencil／キーボード：** ペンも通常入力可。「注釈」モードだけ矢印・升マークを記録し、対局の着手と分離。タッチ／マウスにも同じ注釈操作を提供。`←/→` で棋譜を一手移動（テキスト入力・盤フォーカス時は奪わない）、盤にフォーカス中は矢印で升選択、`Return` で選択・着手、`Esc` で解除、`⌘S` で記録。運指だけで成りと持ち駒を選べる。
- **時計・終局：** GUI が単調時計で手番のみを計測。`go btime … wtime … byoyomi …` はミリ秒。持ち時間が尽きてから秒読みを消費し、秒読みは着手ごとに戻る。手の確定／有効な `bestmove` の受信時刻が締切未満なら採用、締切以降は切れ負け。成りの選択や通信往復もその手番の時間に含む。エンジン対局の時計は接続準備完了後に開始。バックグラウンド中の対局継続は保証せず、復帰時に締切と接続状態を判定する。投了・詰み・入玉宣言（適法性を GUI が判定）・千日手（連続王手含む）・時間切れ・中断を結果として区別。通信断や異常終了は中断として棋譜を保存、勝敗にはしない。時計が動く間は対局と解析を同じエンジンに混在させない。フィッシャー（`binc/winc`）・エンジン同士の自動対局・オンライン対人はこの案の受入対象外。
- **棋譜：** 元の初期局面・対局情報・手順木・時刻／消費時間・コメント・検討結果を端末内へ保存。開き直して枝と注釈を復元。Mac↔iPad はまず Files／AirDrop で明示的に受け渡し、アカウント同期は前提外。[KIF/KIFU](http://kakinoki.o.oo7.jp/kif_format.html) は Shift_JIS 系 `.kif` と UTF-8 `.kifu` の取り込み（拡張子だけに依存しない）、書き出しは UTF-8 `.kifu`。KIF の変化手順を保持。[CSA](https://www.computer-shogi.org/protocol/record_v3.html) は v2.2 と v3.0 を取り込み、書き出し v3.0。CSA は本譜と消費時間を扱い、変化や独自注釈は出力しないことを欄内に表示。SFEN は **局面だけ**をコピー／貼り付け、手順も必要なら USI `position … moves …` として分ける。棋譜の解析・合法手判定は [SwiftShogi](https://github.com/kk-no/SwiftShogi)（MIT）を候補とし、日本語棋譜の読み書きとルールの適合性を実データで確かめてから採用。

## 4. USI の状態と競合の扱い

[USI 原案](https://hgm.nubati.net/usi.html) と、秒読み・`gameover`・入玉を含む [将棋所の USI 定義](https://shogidokoro2.stars.ne.jp/usi.html) を参照対象にする。初回 `usi → id/option* → usiok → setoption* → isready → readyok → usinewgame`。対局開始時は準備を再確認し、各探索の `position startpos|sfen … [moves …]` の直後に `go`。履歴を送るのは千日手など過去局面を必要とするため。`go mate → checkmate` は通常の `bestmove` と別プロトコルなので受入対象外。

- 1 接続につき未完了の `go` は 1 件。`info` は候補と探索の局面にひもづけ、局面が変われば隠す。`score cp` は当該探索の視点から先手視点に変換し、符号を反転するときは上下限も反転。`mate` は別扱い。エンジン間で評価値の尺度が同じとはみなさない。
- `bestmove … ponder …` で得た相手の予想手が合法で `USI_Ponder` 有効なら、仮想局面に `position; go ponder`。実着手と一致 → `ponderhit`、不一致 → `stop` の後に旧 `bestmove` を受け取って捨ててから、実局面を送る。対局の盤には予想手を確定しない。
- 検討切替・終局・切れ負けで探索中なら `stop` → 終端受信。検討の `bestmove` は着手ではない。タイムアウト・EOF 時は旧接続を閉じてから手動で再接続し、応答待ちのまま次の `go` を送らない。勝敗が確定した対局ではエンジン視点で `gameover win|lose|draw`。切断では送らず、勝敗なしの中断ではセッションを閉じる。アプリ／プロファイル終了は `quit`、終了しなければプロセス回収。
- USI の行には探索 ID がない。**`stop` 後の終端受信が次の探索の境界**。受け手側は接続の世代と探索 ID と棋譜のノード ID（同手数の別枝を区別）で UI 更新を絞る。探索なしの `bestmove`、`ponderhit`／`stop` より前の先読み応答、`stop` より前の無制限探索の `bestmove` は診断し無視。現探索の違法な手は適用せず、プロトコル異常として中断。終端を二重送信する非準拠エンジンは、次の探索にまたがると stdio だけでは完全に識別できない。

## 5. スタック・owner・公開と配布

1. **スタック推奨：SwiftUI ＋ Swift Package ＋ Xcode。** `temple-t -t swiftui -f ios` を起点に、Xcode の Supported Destinations にネイティブの Mac を追加。iOS/iPadOS 18 をテンプレートの起点、macOS 15 を対応案とし、Package の対応プラットフォームに Mac を追加。盤・棋譜・USI の型とセッションを共有、`Process` は `#if os(macOS)` 配下。テンプレートは `ios` と `macos` を同時に指定不可。`ios` のみ `<Name>Simless` のリンクと App Store Connect スキルが付く（ローカル `temple-t/src/templates/swiftui.rs:30–42,68–98,153–166`）。[Apple のマルチプラットフォームターゲット](https://developer.apple.com/documentation/xcode/configuring-a-multiplatform-app-target)。差分が大きければ別 macOS ターゲット＋共有 Package。Catalyst の [`Process`](https://developer.apple.com/documentation/foundation/process) 自体は利用可能だが、Mac UI はネイティブを選ぶ。「iPad 用アプリを Mac で実行」は iOS API のためローカル起動経路を満たさない。
2. **owner 推奨：`smartcrabai`。** 既存の SwiftUI 計画と同じ owner、GUI と API は別リポジトリ／契約で分離。公開 OSS として運営する判断なら個人の `takumi3488` が代案。`shogi-schedule` と同一 owner にそろえる理由はない。
3. **可視性推奨：非公開。** 自分用の運用を先に成立させ、公開するなら GUI と API の公開範囲・ライセンスを別に決める。private SwiftUI テンプレートの CI は Linux ARC の Renovate マージのみ、Xcode テストはない。`smartcrabai` の自前 macOS runner は現状 Xcode CLT のみ。GUI の CI は Xcode 付き GitHub-hosted macOS を選ぶ。公開化を CI の回避策にしない。

**GPL とライセンスの判断。** [やねうら王](https://github.com/yaneurao/YaneuraOu#ライセンス) は GPLv3、[Apery](https://github.com/HiraokaTakuya/apery) は GPLv3 以降、[技巧](https://github.com/gikou-official/Gikou) と [dlshogi](https://github.com/TadaoYamaoka/DeepLearningShogi) も GPL-3.0。探索コード、評価モデル、定跡は個別に許諾確認。水匠は版によって探索部と配布形態が異なり、[水匠10の配布告知](https://yaneuraou.yaneu.com/2025/05/15/about-the-distribution-of-suisho-10/) は評価関数を再配布できる根拠にならない。リゼロ評価関数は上記 README に個別の自由利用の記載あり。推奨 B ではアプリも API ラッパーもエンジン／重みを同梱・配信せず、本人が配置した独立プロセスに標準 USI で接続する。通常の GPLv3 はネットワーク経由で使うだけならコードの配布ではない。将来、エンジン入りコンテナや Mac の同梱アーカイブを他者に配るなら別途 GPL と重みの条件が発生する。

**組み込み案 A の配布リスク。** iOS/iPadOS に `Process` はなく、一般の子プロセス起動に依存できない。既存の [iOS 移植例](https://select766.hatenablog.com/entry/2022/10/21/190100) は C++ をスレッドに載せる方式。自分の端末に直接入れて私用するのと、静的リンクした一体物を他者に配るのは別。後者は [GPLv3 §§5–6, 10](https://www.gnu.org/licenses/gpl-3.0.html) の適用範囲、対応ソース・再配布、該当する場合のインストール情報、追加制限禁止が問題になる。Apple のストア規約との抵触は [FSF の VLC 事例](https://www.fsf.org/blogs/licensing/vlc-enforcement) がある一方、現在も [Lichess](https://apps.apple.com/us/app/lichess-online-chess/id968371784) のような [GPL ソース公開](https://github.com/lichess-org/mobile) の掲載例がある。掲載は適合保証でなく、一律禁止とも断定しない。例外許諾には関連する権利者の許可が必要。非公開 repo・内部 TestFlight だけでは第三者配布の義務は消えない。App Review [2.5.2](https://developer.apple.com/app-store/review/guidelines/) の実行コード制限もあるため、iOS に後から実行ファイルを追加する設計は選ばない。

| 配布先 | 推奨と条件 |
|---|---|
| iPhone・iPad | **本人の端末はまず Xcode 署名で直接インストール**。Apple Developer Program／App Store Connect でベータ運用が必要なら、エンジンなしのビルドのみ [内部 TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview)。内部テスターは Connect ユーザー、ビルドは最長 90 日。TestFlight は公開配布を想定したベータ用（[Review 2.2](https://developer.apple.com/app-store/review/guidelines/)）。永続的な私用専用の配布経路としては前提にしない |
| Mac | **本人にはローカル Xcode ビルド、他の Mac へ配る場合は Developer ID 署名＋Hardened Runtime＋[公証](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)のストア外 `.app`**。GUI は App Sandbox なしで、エンジンは別途インストール。Mac App Store の Sandbox では [ファイル選択権限／security-scoped bookmark は外部プログラムの実行権を与えない](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)。Mac TestFlight 自体は可能だが、同じ外部エンジン起動経路は未検証で推奨しない。ストアを優先するなら遠隔専用にする |

## 6. Quint と状態図

- [モデル `usi.qnt`](usi.qnt)
- [USI セッション図 PNG](usi-protocol.png)（[SVG](usi-protocol.svg)）
- [対局・検討状態図 PNG](game-state.png)（[SVG](game-state.svg)）

モデルは 1 エンジンセッションと、手番・持ち時間 1 tick・秒読み 2 tick の対局を抽象化。`combinedInvariant` で探索数、`readyok` 前／異常終了後の送信禁止、古い局面の着手・PV 混入防止、時計と終局の整合を検査。正常通信、先読み一致・不一致、早すぎる `bestmove`、検討切替、異常終了・再起動、秒読み切れと遅着などを `run` テストにする。盤の合法手や入玉の判定、KIF パーサー、JSON フレーム、実時間や通信 I/O はモデル外。

検証（Quint 0.34.0、`docs/spec/` で実行）:

| コマンド | 結果 |
|---|---|
| `quint typecheck usi.qnt` | 成功 |
| `quint test usi.qnt` | 11 件成功 |
| `quint run usi.qnt --invariant=combinedInvariant --max-samples=2000 --max-steps=30 --seed=0x93 --verbosity=1` | 2,000 経路、反例なし。全状態の網羅証明ではない |
| `rsvg-convert` で両図を PNG 化 | 1500×900 px、2 枚を目視確認 |

## 7. doneMeans 叩き台（文言はオーナーが決める）

1. Mac で別途インストールしたやねうら王を登録。エンジン名と `option` 一覧が出る。`USI_Hash` などの変更を次の準備に反映し、実際の対局を終えて棋譜を保存できる。
2. iPhone と iPad を自宅 API につなぎ、同じエンジンプロファイルで人間対エンジンを開始できる。検討では候補・読み筋・評価が局面に追随し、旧探索の `bestmove` と遅延 `info` は盤や候補欄に反映されない。設定された範囲で `MultiPV` が複数表示される。
3. 合法な移動・持ち駒・任意成り／強制成りができ、二歩と自玉放置は人間入力・エンジン出力とも盤を変えない。先読み一致・不一致、秒読み切れ直前／締切以降、投了・入玉宣言・切断を区別する。終了後に遅れて届いた手を指さない。
4. 日本語を含む Shift_JIS KIF／UTF-8 KIFU／CSA 棋譜を開き、一手ずつ戻る／進む。KIFU で保存し直して本譜・対応する変化を復元できる。CSA で本譜、SFEN で持ち駒と手番を含む局面が往復する。通信なしでも読み書きできる。
5. iPad 横置きで盤・手順・候補を同時に表示、狭い Split View と iPhone でも主要操作が隠れない。iPad の Pencil 注釈と Mac のキーボード着手／棋譜操作ができる。遠隔エラー通知が出ていても別の棋譜を開いて再生できる。
6. PR の証跡：**simless** の `render all --matrix` と `act … --png`（iPhone・iPad、成りとエラー時の盤操作）、`test all`・対象の `test ui` 出力。タイミング等の実 Simulator 確認は専用端末で **simslim** `on <UDID>` → 対象 XCUITest／実 API → `off <UDID>`。`xcresult` と PNG を添付。simless は native Mac・実機 Pencil・LAN 権限の証明には使わない。Mac の native ビルドで実 `Process` を起動し、stdout の USI ログと Mac 画面を保存。iPad 実機で Pencil、実機 iOS/iPadOS で LAN 許可／拒否と署名済みインストールを確認。通信ログはトークンを入れない。

**承認事項：** B（推奨）か A／C か、`smartcrabai`・非公開でよいか、本人用 Xcode 配布と TestFlight のどちらが必要か、doneMeans の文言。今回作成は仕様・モデル・図のみ。repo 作成・temple-t 生成・push・アプリ動作確認は未実施。
