# リスニングカレンダー — 選択された3案の実装確認

- 日付: 2026-10-29
- 対象: 既存Flutterアプリのカレンダー部分。Webプロトタイプではなく実際の `_ActivityHeatmapCard` を描画。
- source visual truth: [selected-mock.png](docs/design/calendar/selected-mock.png)
- implementation: [dark](docs/design/calendar/implemented-dark.png) / [light](docs/design/calendar/implemented-light.png)
- 再現: `flutter test tool/preview_calendar_test.dart --reporter expanded`

## 比較条件

元画像は853×1844px、想定390×844論理px。実装画像は780×2220px、390×1110論理px、2倍密度。いずれも2026年10月、29日選択、アーティスト表示。元画像と実装を同じ画像確認入力で開き、論理幅390pxを基準に月移動・曜日・週単位の画像グリッド・合計バー・選択表示を比較した。

実装キャプチャはスクロール可能なカード全体で、既存アプリのプレイヤー・ナビゲーションは対象外。日付選択コントロールと上位曲一覧を維持しているため、元画像より縦に長い。日付の対応、画像の欠落、選択状態、バーの比較可能性はフル解像度で判別でき、別の拡大画像は不要だった。

元画像の架空ジャケットの複製ではなく、アプリ既存の `assets/demo_art` をデータ経由で表示。表示名・回数は検証用スナップショットに基づくためモックとは異なる。実利用では既存のMediaPlayer経由の画像取得を使用し、新しい外部画像サービスは追加していない。

## 指摘と修正履歴

1. 初回キャプチャでは非同期画像のデコード完了前に撮影していた。プレビュー用テストで画像を事前ロードし、再撮影で表示を確認。実装の画像を代用品で埋めていない。
2. 通常サイズで週の合計がバーの下にあり、月操作にも余分な高さがあった。合計をバーの右へ、今日ボタンを月操作と同じ行へ移動。大きな文字では縦配置に戻す。
3. 「途中」表示の有無でバー領域の幅が変わり、週の比較が不正確だった。右のラベル領域を共通幅に固定。再撮影で各週のバー領域と比率を確認。
4. 日別の合計だけがあり曲別詳細のない日を0回と表示しないよう修正。記録なし、記録された0回、詳細なし、未来の日を区別。

## 必須観点

- **文字**: 既存テーマの文字階層を使用。キャプチャではNoto Sans JPをロード。iOSの実フォントは実機確認の対象。日付・週合計・選択内容は読み取れる。
- **配置**: 日曜始まりの月間グリッド、正方形ジャケット、週単位のまとまり、月移動、今日への復帰を確認。大きな文字のため日付セレクターも維持。
- **色**: 既存テーマから取得し、黒／ミントとライトテーマを確認。未来は弱め、選択日には輪郭を付ける。
- **画像**: 架空データの既存画像を正常表示。曲のジャケットとアーティストの代表曲のジャケットを切り替える。読込失敗はアルバムアイコン、未観測日は空欄。デコードは256×256に制限。
- **内容**: アーティストは曲別上位5件に切り詰める前の全対象曲を合算。日別データはスナップショット差分であり、再生イベントの完全な日次履歴ではない。実ライブラリに十分な記録がない場合、推定値でカレンダーを埋めない。

## 検証

- Flutter 3.47.8 / Dart 3.13.7。
- 静的解析に問題なし。
- アプリ全体の259テストが成功。加えて、プレビュー描画テストが成功。
- 月移動・今日・未来の日・表示切り替え・アーティスト合算・欠測・フィルター変更・曲別詳細なし・拡大表示の状態引継ぎをWidgetテストで検証。
- 320／390論理px・文字サイズ2倍でカレンダー部分のレイアウトを検証。既存概要画面全体の文字サイズ2倍で発生する別領域のオーバーフローは、この機能の検証対象から分離している。
- ダーク／ライトの実Widget描画を保存。ブラウザー画面やiOS実機のキャプチャではない。iOS上の画像取得・タッチ操作は未確認。

## 残る確認

- iOS実機でのジャケット取得、VoiceOver、実フォントと操作感。
- カレンダーの対象期間は既存の約12週間を維持。より古い月への拡張は別途対応。

final result: passed

この判定はカレンダー部分のデザイン・Flutter描画の確認に限定し、iOSリリース検証や権利クリアランスの完了を意味しない。

---

# 紹介ページ — 2案目の実装確認（2026-11-15）

- source visual truth: `docs/design/homepage/selected-mock.jpg`（会話で2番目に表示された生成モック）
- implementation screenshot: `docs/design/homepage/desktop-dark.jpg`
- full-view comparison evidence: `docs/design/homepage/comparison.jpg`（左: モック、右: 実装）
- focused comparison evidence: `docs/design/homepage/comparison-detail.jpg`（2画面と外枠）
- viewport: 1488 × 1058 CSS px、devicePixelRatio 1。ソース1487 × 1058px、ブラウザーの撮影結果1473 × 1047px。撮影APIによる約1%の差と右スクロールバーは欠陥判定から除外し、配置・比率・可読性を比較。画像の縦横比は変更していない。
- state: 日本語、ダーク、先頭、FAQ閉。390 × 844（日本語/英語）、320 × 720、768 × 1024も確認。

## 指摘・修正履歴

1. [P2・解消] 外枠なしの実装に対し、ユーザーからiPhone風外枠の追加指定。Product Design同梱のラスターベゼルを `docs/assets/iphone-bezel.png` として利用。スクリーンショットの比率を維持し、カメラが見出しに重ならないセーフエリアを設定。`desktop-dark.jpg` と `comparison-detail.jpg` で外枠と内容を確認。
2. [P2・解消] 320px幅の見出しが「計」だけの行になった。日本語の見出しを意味のまとまりで分割して折り返すよう変更。修正後の `mobile-320.jpg` では「音楽ライブラリの」「再生統計」の2行。横はみ出しなし。
3. 最終全体比較を `comparison.jpg` に再保存し、実画面を確認。未解消のP0/P1/P2なし。

## 必須観点

- **文字**: 既存のシステムフォント系を使用。見出し・本文・ナビの階層を維持。説明は短い機能の事実に限定。320px幅は見出しを単語のまとまりで改行。
- **配置**: 左232pxの固定ナビ、左側の機能説明、右側の2画面を踏襲。860px以下は上部ナビに切り替え。320/390/768px幅で横はみ出しなし。詳細は拡大可能。
- **色**: 背景 #050b0b、ミント #53dfb5、控えめな緑の罫線。ユーザー指定に合わせ初期表示はダーク。保存済みライト設定と切り替えは維持。`desktop-light.jpg` も撮影。
- **画像**: 実際の日本語・英語スクリーンショット、既存の正式アイコンとApp Storeバッジを使用。ベゼルは同梱PNG、CSSで描き直していない。object-fit:containで画面を歪めず、カメラ部分と分離。画像寸法を明示してレイアウト移動を抑制。
- **内容**: 紹介ページのため架空のライブ統計は追加しない。日々の記録は記録間の差分であることと、毎日のバックグラウンド取得を保証しない点を保持。プライバシー・利用規約・GitHub・リリースのリンクを保持。

## 意図したモックとの差分

- 生成ロゴとミント色のApp Storeボタンは、既存の正式ブランド画像・公式ダウンロードバッジを使用。
- ナビは装飾アイコンを省きテキスト中心。説明文字は実用的な16px基準。
- 架空の抜粋統計カードは作らず、記録セクションには既存のiPad画面を使用。
- iPhone画像のステータス情報やホームインジケーターは架空に描き足さず、元画面とベゼルのみ表示。

## 検証

- IAB実ブラウザー: 日本語→英語のメニュー操作、翻訳・画像・App Store URLの切り替え、ライト→ダーク、スクリーンショット拡大と閉じる、FAQの開閉、ナビ移動と選択表示を確認。
- コンソールのwarning/error: なし。日本語・英語の画像読込失敗: なし。
- `node --check docs/assets/home-ui.js`、`node --check docs/assets/site.js`: passed。
- HTMLのローカル参照、セクション参照、ID重複チェック: passed。
- `git diff --check`: passed。
- スキルによる別担当の読み取り専用レビュー実施。初期ダーク表示はユーザー指定に沿う意図した変更として確認。
- Flutter/実機/リリースチェックは未実施: 静的な紹介ページのみの変更で、アプリコードには触れていない。公開・コミットはしていない。

## Follow-up Polish

- 別OSの日本語フォントでの行幅差はシステムフォントに依存。
- 小画面では詳細な統計は画面をタップして拡大する構成。

final result: passed

## 主要機能の追記（2026-11-15）

- 対象: 採用済みデザインを維持し、`#more-features` に4項目とiCloudのFAQを追記。
- 根拠: `overview_recaps.dart`（週・月・年の集計とPNG保存/共有）、`library_section.dart`（検索）、`settings_filters.dart`（CSV/JSON）、`playing_section.dart`（再生中情報）、`SongBriefWidget.swift`（ウィジェット）、`settings_snapshots.dart`（同じApple IDでのiCloud同期）。別担当の読み取り専用レビューでも確認。
- リキャップ・ウィジェットは保存記録に基づくこと、歌詞は取得できるものを表示することを明記。細かな設定、分析指標、個別のフィルターは掲載しない。
- implementation evidence: `docs/design/homepage/features-desktop.jpg`（1488×1058 CSS px、日本語、ダーク）および `features-mobile-en.jpg`（390×844 CSS px、英語、ダーク）。どちらもdevicePixelRatio 1。既存の撮影APIの縮小とスクロールバーを含む。新規テキストセクションは生成モック外の意図した追加。
- 文字: 既存のシステムフォント、17pxの項目名と14pxの説明。配置: PCは2列、600px以下は1列。色: 既存トークンのみ。画像: 新規画像を増やさず、ヒーローと既存画像を維持。内容: 全4項目の翻訳を確認。
- ブラウザーで追加セクション、英語切り替え、iCloud FAQ開閉を確認。390px幅で横はみ出しなし。console warning/errorなし。
- セクション参照・ID重複・日英テキスト対応チェックと `git diff --check` が通過。静的な説明追加のためFlutterテスト・実機テストは対象外。
- 未解消のP0/P1/P2なし。細かな機能を列挙しない範囲で、主要機能の全体像を補完。

final result: passed

## コミット前レビュー（2026-11-15）

- Web差分のみを再レビュー。JavaScript構文（home-ui/site/home-theme）、HTMLタグ構造・ID・アンカー・ローカル参照・画像破損・日英属性・差分空白チェックが通過。
- スクリーンショットのリンクには翻訳済みの説明があるため、内側の画像altを空にして日本語の重複読み上げを解消。本文スキップ・asideラベルも翻訳対象に統一。
- 秘密情報のパターンチェックと別担当レビューで該当なし。キャプチャはデモライブラリのデータ。アプリの未コミット差分・ローカル作業ファイルはステージ対象外。

final result: passed

## 最新実装の撮影・ギャラリー更新（2026-11-15）

- source visual truth: 採用済み `docs/design/homepage/selected-mock.jpg`。黒・ミント、サイドナビ、iPhone外枠の構成を維持。新しい画面・データ・ギャラリーは今回のユーザー指定による変更。
- implementation screenshots: `refreshed-hero.jpg`、`screens-desktop.jpg`（1488×1058 CSS px）、`screens-mobile-en.jpg`（390×844 CSS px）。devicePixelRatio 1。IAB撮影APIの出力はスクロールバー・既存の約1%縮小を含む。
- full-view comparison: `refreshed-comparison.jpg`（左モック、右最新画像の実装）。重要な画像領域は原寸の `docs/assets/screenshot-iphone-rankings.png`、`screenshot-iphone-calendar.png`、`screenshot-iphone-overview.png`、`screenshot-ipad-library.png` でも個別に開いて確認。
- 文字/配置/色: 既存のWeb書体・文字階層・余白・黒/ミントのトークンを維持。ギャラリーは4列、狭い幅は2列。説明を増やさず各画面名だけを掲載。390px幅の横はみ出しなし。
- 画像/内容: 最新の実アプリFlutterウィジェットを撮影。画面内のUI・値・グラフを画像編集で描き足していない。日本語/英語それぞれ電話7画面＋タブレット2画面、合計18枚。電話430×932 CSS相当を2倍の860×1864、タブレット1366×1024を2倍の2732×2048で保存。写真の置き換え以外にアプリUIを別実装していない。
- 撮影はWindowsのFlutterテスト描画で、読み込んだNoto Sans JPを使用。iOS実機・シミュレーターのOS表示やiOS固有のフォント描画を検証したものではない。Webには「掲載画面はデモデータです」と明記。
- データ: ツール内だけの40曲・8アーティスト・12アルバム・101日分の架空データ。上位662/489/371回など比例バーの比較が分かる差を付けた。再生・スキップの累積値から日次記録を生成し、最後の記録と概要の値を一致。2026-11-15 11:30以後の記録や未来の日の再生は作っていない。ジャケットは既存demo_art、歌詞はオリジナルの架空文。
- 再撮影: `flutter test tool/capture_website_test.dart --dart-define=SONGBRIEF_SCREENSHOT_MODE=true --reporter expanded`。別日の再撮影ではツールの撮影日ガードとfixture基準日を更新。撮影用データ・設定・フォント変更はtool内のみで通常利用へ影響しない。

### 修正・比較履歴

1. 型の混同（intlとdart:uiのTextDirection）とテストのisCloudItem指定漏れを修正。既存の未コミット年ラベル実装は維持。
2. 大きな文字で見つかった分析ラベルと多様性スケールの表示あふれを修正。分析ラベルは1.3倍超で縦配置し、操作可能な場合の矢印を維持。
3. 最初の撮影のカレンダーの未デコード画像・タブレットの日本語フォント不足を撮影ツールで修正し全18枚を再撮影。カレンダーのジャケット、数字、将来日の空欄を原寸確認。iCloud確認中の一時状態は撮影設定で同期オフにして除外。
4. 最終サイトをIABで確認。日本語のカレンダー拡大・閉じる、英語への画像・ラベル切り替え、ギャラリー4画像の読込、モバイル幅を検証。console errorなし。

### 検証結果

- `flutter test test/listening_maps_widget_test.dart --reporter expanded`: 22件通過（最終修正後に再実行）。
- `dart analyze lib/src/features/home/home_screen.dart tool/capture_website_test.dart tool/fixtures/website_demo.dart test/listening_maps_widget_test.dart`: No issues found。
- 撮影ツール最終実行: 通過。fixture整合性・日時・画像サイズ・描画例外のチェックを含む。
- Web参照・日英属性・セクションID・PNG18枚の寸法/破損検証、`git diff --check`: 通過。
- iOS実機テスト・リリースチェック・公開は未実施。今回はローカルでの修正と撮影、紹介ページへの組込み。
- 未解消のP0/P1/P2なし。

final result: passed

## アプリのブランドアイコン配置（2026-11-15）

- タブレットのNavigationRail上部のgraphic_eqアイコンを既存正式アプリアイコンに差し替え（44px）。720px未満の電話レイアウトではSongBrief見出しの左に同じ画像を38pxで配置。タイトル・ナビとの重複読み上げを避け画像は装飾扱い。
- 既存の `assets/branding/songbrief_icon_ios.png` を共通ウィジェットで使用し、新しいアセットや依存を追加しない。タブレットはヘッダーに二重表示しない。
- 撮影ツールを再実行し日英18枚を更新。`screenshot-iphone-overview.png` と `screenshot-ipad-library.png` を原寸で確認。抜粋確認画像: `docs/design/homepage/phone-branding.png` と `tablet-branding.png`。
- 撮影テスト通過、`flutter test test/listening_maps_widget_test.dart --no-pub --reporter expanded` 22件通過（狭幅・拡大文字を含む）、`dart analyze lib/src/features/home/home_screen.dart` No issues found。
- iOS実機の確認・コミット・公開は未実施。

final result: passed

## 全5タブのフラット面調整 — 2026-11-20

- 比較対象: 直前のスマホ版ライト／ダークの「再生中」モック。実装はデモ1,000曲、ブラウザーの390×844 CSS pxで確認。
- 初回比較では、グラフの曜日が固定プレーヤーの下に入り、概要の指標に影、設定の項目に個別の囲いが残っていた。
- 修正後、スマホのグラフをコンパクトにして曜日まで確認できるようにした。概要の指標と設定の選択行を罫線で区切り、モノテーマの選択色とボタンを無彩色に揃えた。
- 再撮影で再生中のライト／ダークと全タブの遷移、再生傾向の期間切り替え、設定でのライト変更を確認。モックと異なり、Web検索も使えるよう既存リンクを残した。iOS 固有の描画は Web 比較の対象外。

final result: passed
