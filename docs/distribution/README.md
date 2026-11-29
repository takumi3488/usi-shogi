# 配布と実機確認

配布先はオーナーの決定どおり、iPhone・iPad が内部 TestFlight、Mac が本人用の Xcode ビルド。アプリにエンジン・評価関数・定跡は入れない（GPL と配布権の理由は `docs/spec/phase1.md` §5）。

## 現状（2026-11-29）

| 項目 | 状態 |
|---|---|
| Team | `673KN54RQ5`（`Config/Shared.xcconfig` の `DEVELOPMENT_TEAM`） |
| Bundle ID | `com.takumi3488.usishogi`、UNIVERSAL（iOS と macOS）、Developer ポータル ID `UBZF5G32T4`。API で作成済み |
| App Store Connect のアプリ | **未作成**。API では作れないため、オーナーが Web で作る（下の 1） |
| 輸出規制 | `ITSAppUsesNonExemptEncryption = NO`（標準の HTTPS/WSS のみ） |
| ローカルネットワーク | `NSLocalNetworkUsageDescription` を設定済み。自宅 API へ LAN 直結するときに OS が許可を尋ねる |

## 1. App Store Connect のアプリを作る（オーナー、Web ログインが必要）

App Store Connect → アプリ → ＋ → 新規 App。

| 欄 | 値 |
|---|---|
| プラットフォーム | iOS（Mac は TestFlight の対象外。将来 Mac も配るならここで macOS も選ぶ） |
| 名前 | USI将棋（使用済みなら「USI将棋 研究」など） |
| プライマリ言語 | 日本語 |
| バンドル ID | `com.takumi3488.usishogi` |
| SKU | `usishogi` |
| ユーザアクセス | フルアクセス |

作成後、アプリ ID（数字）を控える。以降 `APP_ID` と書く。

```sh
asc apps list --bundle-id com.takumi3488.usishogi --output table
```

## 2. ビルドしてアップロードする

署名は自動。App Store Connect API キー（Admin か App Manager）で証明書とプロファイルを取得する。キーの値は表示・コミットしない。

```sh
KEY_ID=…; ISSUER_ID=…; KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_$KEY_ID.p8
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID")

# CURRENT_PROJECT_VERSION はアップロードごとに上げる
xcodebuild archive -workspace UsiShogi.xcworkspace -scheme UsiShogi -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/UsiShogi-iOS.xcarchive \
  CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" "${AUTH[@]}"
xcodebuild -exportArchive -archivePath build/UsiShogi-iOS.xcarchive -exportPath build/export \
  -exportOptionsPlist Config/ExportOptions-AppStore.plist "${AUTH[@]}"

asc builds upload --app "$APP_ID" --ipa build/export/UsiShogi.ipa --wait \
  --test-notes "盤・棋譜・検討・自宅 API 接続の確認" --locale ja
```

## 3. 内部 TestFlight

内部テスターは App Store Connect のユーザーに限る（審査なし、ビルドは 90 日で失効）。

```sh
asc testflight groups create --app "$APP_ID" --name "内部" --internal --access-all-builds
asc testflight testers add --email "<Connect ユーザーのメール>" --app "$APP_ID" --group "内部"
```

端末に TestFlight アプリを入れ、招待メールから入れる。

## 4. Mac（本人用）

```sh
xcodebuild build -workspace UsiShogi.xcworkspace -scheme UsiShogi -configuration Release \
  -destination 'platform=macOS,arch=arm64' -allowProvisioningUpdates
```

App Sandbox なしでビルドする（`Config/UsiShogi.entitlements` は空のまま）。エンジンは別に入れ、アプリの「エンジン」から実行ファイルを登録する。

## 5. オーナーの実機で確かめること

simless と Simulator では証明できない項目。

| 確認 | 手順 | 期待 |
|---|---|---|
| 署名済みインストール | 3 の TestFlight から iPhone と iPad に入れる | 起動し、同梱の棋譜を開いて一手ずつ進む・戻る |
| LAN の許可 | 自宅 Wi-Fi で、LAN 内の API（`wss://<自宅ホスト>`）を設定して接続 | 初回に OS のローカルネットワーク許可が出る。許可で `GET /v1/engines` が一覧を返し、検討が始まる |
| LAN の拒否 | 設定 → プライバシーとセキュリティ → ローカルネットワークで本アプリをオフにして再接続 | 接続欄に失敗理由が出る（全体を覆う表示はない）。棋譜の読み込みと再生はそのまま使える |
| Pencil の注釈 | iPad で「注釈」をオンにし、Pencil で矢印と升の印を書く。オフにして Pencil で駒を動かす | 注釈は局面ごとに残り、着手と混ざらない。オフでは通常の着手になる |
| 人間対エンジン | 自宅 API のプロファイルで対局を始め、数手指して投了 | エンジンの手が盤に入り、時計が動き、棋譜を KIFU で保存できる |

トークンは各端末のキーチェーンに保存される。ログやスクリーンショットにトークンを含めない。
