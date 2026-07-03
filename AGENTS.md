# Pomegranate プロジェクトガイド

この文書は、Pomegranate の目的、設計上の重点、アーキテクチャ、現在のファイル構造を、開発者とコーディングエージェント向けにまとめたものです。内容は 2026-07-02 時点の作業ツリーを基準にしています。ファイルの追加・削除や責務の移動を行った場合は、この文書も更新してください。

## プロジェクトの目的

Pomegranate は SwiftUI で作られた macOS 向けデスクトップコンパニオンのプロトタイプです。目指しているのは、完璧で機械的なアニメーションではなく、少し戸惑い、反応がわずかに遅れ、視線や声に小さな揺らぎがある「生きているような不器用さ」です。

現在の主な機能は次のとおりです。

- `idle`、`thinking`、`listening`、`surprised` の状態から表情と動きを生成する。
- カメラの顔位置と距離、マイクの音量をキャラクターの視線や反応に反映する。
- 図形だけの試作キャラクター、4体の公式キャラクター、ユーザーが読み込んだ画像の簡易リグを同じモーション値で動かす。
- 保存したキャラクターを、すべてのデスクトップに表示できる小さなフローティングペットとして呼び出す。
- 音声入力、Ollama によるローカル会話、macOS 標準音声または任意のローカル Neural TTS による読み上げをつなぐ。
- 通常の会話はオンデバイスに保ちつつ、ファイル・コマンド・アプリ操作などは、ユーザーが選んだ場合に限り localhost の Codex App Server へ渡す。
- Codex がコマンド、ファイル変更、追加権限を要求したときは、実行前にアプリ内で個別承認を求める。

これは Beta v0.1.0 の研究・試作段階です。完成品らしさよりも、仕組みを追いやすく、挙動を試しながら育てられることを優先しています。

## 重視している点

### 1. 「不器用な生命感」を数値として扱う

`HesitateCore` はキャラクターの意味的な状態と、confidence、awkwardness、speech energy を保持します。`CherryConnection` は状態変更後のためらい、呼吸、瞬き、視線の揺れ、口の動きなどを `MotionParameters` に変換します。レンダラー側へ状態判定を散らさず、この変換経路を中心に保ってください。

### 2. 入力・判断・動き・描画の境界を分ける

基本のデータフローは次のとおりです。

```text
camera / microphone ──> trilobite Engine ──┐
                                           ├─> Cherry Connection ─> MotionParameters
UI / Ollama / Codex ──> Hesitate Core ─────┘                         │
                                                                      ├─> Awkward Engine
                                                                      ├─> Official Characters
                                                                      └─> Image Rigging / Pet
```

- `trilobite Engine` はカメラ、マイク、音声認識と権限状態を担当する。
- `Hesitate Core` は意味的な状態とローカル会話を担当する。
- `Cherry Connection` は入力と状態を描画用パラメータへ変換する唯一の橋を担当する。
- 各レンダラーは受け取った `MotionParameters` の描画に集中する。

### 3. ローカル優先と明示的な外部接続

Ollama と Neural TTS は localhost の任意サービスで、モデルをアプリへ同梱しません。Codex 連携も localhost の WebSocket のみに制限し、通常は read-only sandbox、`on-request` 承認、user reviewer でスレッドを開始します。外部サービスへ渡る可能性がある情報は UI で説明し、暗黙に接続や権限昇格を行わないでください。

### 4. ユーザーに見せる進行状況と承認

生成中は「接続中」「生成中」「コマンド実行中」などの短い状態を表示します。内部推論を表示する設計ではありません。Codex のコマンド、ファイル変更、追加権限は承認カードを経由し、キャンセル時には保留中の承認へ先に回答してから turn を中断します。

### 5. 失敗しても使えるフォールバック

- Ollama の構造化応答が失敗した場合は、プレーンな非ストリーミング、次にストリーミングへフォールバックする。
- モデル応答の JSON が壊れていても、可能なら本文を読み上げ、状態と音声メタデータは安全な既定値へ戻す。
- Neural TTS が使えない場合は macOS の `AVSpeechSynthesizer` へ戻す。
- 未実装の外部 brain は選択可能な完成機能として扱わず、オンデバイスまたは Codex へ安全に戻す。

### 6. 公式キャラクターとユーザー作品を分ける

公式4キャラクターには固定の名前、性格、声、モーション特性、アセットがあります。読み込み画像のキャラクターだけがユーザー編集可能な性格を使います。公式キャラクターの個性を共通設定で上書きしないでください。

### 7. テスト可能な純粋ロジックを残す

JSON 解析、ルーティング、モーション変換、無音判定、文章分割、リグ座標変換などは UI や実デバイスから切り離してテストされています。挙動を変更するときは、該当する純粋ロジックと回帰テストを一緒に更新してください。

## ビルドとテスト

リポジトリルートから実行します。

```sh
xcodebuild -project pomegranate/pomegranate.xcodeproj \
  -scheme pomegranate \
  -destination 'platform=macOS' build

xcodebuild test \
  -project pomegranate/pomegranate.xcodeproj \
  -scheme pomegranate \
  -destination 'platform=macOS' \
  -skip-testing:pomegranateUITests
```

カメラ、マイク、音声認識、App Sandbox、署名に関する通常の macOS 権限確認が発生します。任意の Neural TTS は `scripts/bootstrap-neural-tts.sh` の後に `scripts/start-neural-tts.sh` で起動します。

## 現在のファイル構造

### リポジトリ直下

- `.gitignore` — Xcode のユーザー状態とビルド成果物、SwiftPM キャッシュ、Python 仮想環境、`.pomegranate-tts/`、ログ、`.env` などを Git の対象外にする。
- `README.md` — Beta v0.1.0 の概要、動作中の機能、ビルド・テスト方法、任意の Neural TTS と Codex Agent Mode、公開時の案内を記載する利用者向け文書。
- `AGENTS.md` — プロジェクトの目的、設計原則、構造、各ファイルの責務を記録する本書。
- `docs/PUBLISHING.md` — 初回公開前のプライバシー・秘密情報チェック、Git/GitHub 手順、リリース作成、最終チェックリスト。

### `scripts/`

- `bootstrap-neural-tts.sh` — `.pomegranate-tts/` に Python venv を作り、`mlx-audio` をインストールまたは更新する。
- `start-neural-tts.sh` — TTS 用の環境変数に既定値を設定し、ローカル Python サーバーを起動する。
- `neural_tts_server.py` — `127.0.0.1:8000` で動く簡易 HTTP サーバー。MLX の Irodori-TTS または Qwen3-TTS を遅延ロードし、`POST /v1/audio/speech` を WAV に変換する。`POST /v1/audio/preload` と `GET /` の状態確認も提供する。

### `pomegranate/pomegranate.xcodeproj/`

- `project.pbxproj` — app、unit test、UI test の3ターゲット、ビルド設定、権限説明、署名設定を定義する。ソースは file-system-synchronized group で管理されているため、対象ディレクトリへ追加した Swift ファイルは原則として自動的にターゲットへ反映される。
- `project.xcworkspace/contents.xcworkspacedata` — Xcode workspace がこの `.xcodeproj` 自身を開くための最小メタデータ。

### アプリ直下 `pomegranate/pomegranate/`

- `pomegranateApp.swift` — `@main` の SwiftUI エントリーポイント。`PomegranateAppDelegate` を接続し、共有の `HesitateCore`・`TrilobiteEngine` を `ContentView` と標準 `Settings` シーンへ、Settings 用の `OllamaSession` を `PomegranateSettingsView` へ渡す。Pet 側の別 `OllamaSession` とは、永続化した選択モデルを共有する。
- `ContentView.swift` — キャラクター中心の 1 カラム構成のメイン画面。上部にモード切替(Prototype / Official / Rigging)、下部に状態切替、右上に設定(`SettingsLink`)とデバッグパネル開閉ボタンだけを置く。`MotionParameterTimeline` もここに置く。ウインドウはモード別サイズ(`windowResizability(.contentSize)` 前提): Prototype と Official は最小限の固定サイズ、Rigging のみ広くリサイズ可能。
- `SettingsView.swift` — macOS 標準 Settings ウインドウ(⌘,)。General / Input / Voice / Brain のタブを `Form(.grouped)` で構成し、カメラ・マイク・外観・音声出力・Agent・Ollama 設定を担当する。Settings シーンの content は起動直後に構築されるため、CoreAudio 列挙を伴う `AudioInputSettings` などは `onAppear` まで遅延生成する(即時生成すると起動とテストランナーがハングする)。
- `pomegranate.entitlements` — App Sandbox、音声入力、カメラ、外向きネットワーク client を許可する entitlement。

### `Agent/`

- `PomeAgentSettings.swift` — manual/automatic のルーティング方針、On-device/Codex/Claude Code/Antigravity の provider 表現、外部処理が必要そうな文の簡易判定、UserDefaults 永続化、公式・読み込みキャラクターの性格文を定義する。英語の外部処理シグナルは単語境界で判定し、`latest` などの部分一致を外部へ誤送信しない。現時点で実装済みなのは On-device と Codex。
- `CodexAppServerSession.swift` — localhost 限定の Codex App Server WebSocket クライアント。JSON-RPC 風 envelope、initialize、thread/turn、応答 delta、状態通知、キャンセル、コマンド・ファイル変更・追加権限の承認要求を処理する。追加権限の承認詳細には作業ディレクトリと要求された権限 payload を含める。

### `Hesitate Core/`

- `MotionState.swift` — `idle`、`thinking`、`listening`、`surprised` の意味的な状態を定義する。
- `HesitateCore.swift` — 現在の状態、confidence、awkwardness、speech energy、状態要求時刻を `HesitateSnapshot` として保持する。
- `OllamaModels.swift` — Ollama のモデル・メッセージ・返信・音声感情メタデータを定義する。文字列内の波括弧を壊さず複数 JSON 候補から最適な payload を選ぶ応答 parser も含む。
- `OllamaClient.swift` — `127.0.0.1:11434` の Ollama API client。モデル一覧を取得し、JSON Schema 付き非ストリーミング、通常の非ストリーミング、通常のストリーミングの順で chat を試す(`chat(...)`)。この既存フォールバック連鎖とは別に、プレーンテキストのストリーミングを逐次コールバックで返す `chatStream(...)` も提供し、TTFA 短縮のパイプライン経路でのみ使う。
- `OllamaSession.swift` — モデル選択、接続状態、会話履歴、生成状態を UI 向けに管理する。選択モデルは UserDefaults へ保存して Settings と Pet のセッション間で共有する。性格 instruction を system prompt に加え、reply の本文、motion state、TTS メタデータを `HesitateCore` へ反映する(`send`)。加えて `sendStreaming(...)` は JSON を使わないプレーン応答を `OllamaClient.chatStream` で受け、`OllamaStreamingSentenceExtractor` で一文ずつ確定させて呼び出し元へ通知する。空応答は履歴へ登録せず例外にし、同一セッションの送信が重なった場合は先行送信の終了を待つ。
- `OllamaStreamingSentenceExtractor.swift` — ストリーミングされたプレーンテキストの断片から、確定した先頭文を安全に切り出す純粋ロジック。小数点(`3.14`)や閉じ引用符のように、まだ続きが来るかもしれない曖昧な終端は保留し、次の断片が来てから判定する。On-device のパイプライン読み上げ専用で、`OllamaResponseParser` の JSON 抽出やそのフォールバック連鎖は変更しない。

### `trilobite Engine/`

- `TrilobiteInputSnapshot.swift` — カメラ・マイクの有効状態、権限、音量、顔矩形、視線、顔面積をまとめる入力 snapshot。listening と顔が近いかの派生判定も持つ。
- `TrilobiteEngine.swift` — AVFoundation でカメラと周辺音を取り込み、Vision で顔を検出する。顔位置を視線値へ、顔面積を接近判定へ、音声 sample を平滑化した level へ変換する。
- `AudioInputDevice.swift` — CoreAudio/AVFoundation から入力デバイスを列挙・選択し、UserDefaults へ保存して音声 engine に適用する。会話録音の開始・終了通知も定義する。
- `SpeechInputSupport.swift` — 音声入力状態、認識 backend、確定/暫定 transcript の蓄積、RMS 音量計算、環境ノイズを考慮した無音終了判定などの純粋ロジック。
- `SpeechInputEngine.swift` — マイク入力から会話文を作る音声認識 coordinator。利用可能な環境では `SpeechAnalyzer`、それ以外では `SFSpeechRecognizer` を使い、音量更新、自動終了、再始動、権限、cleanup を管理する。

### `Cherry Connection/`

- `MotionParameters.swift` — body lift、head tilt/bob、eye open/scale、gaze、mouth、brow、cheek warmth からなるレンダラー共通の出力値。
- `CherryConnection.swift` — `HesitateSnapshot` と `TrilobiteInputSnapshot` を時間依存の `MotionParameters` へ変換する。ためらい遅延、呼吸、瞬き、視線、音声反応をここへ集約する。

### `Awkward Engine/`

- `CharacterRenderer.swift` — `Canvas` と SwiftUI shape だけで試作キャラクターを描く。影、胴体、頭、頬、目、眉、口、アンテナを `MotionParameters` で動かす基準レンダラー。

### `Official Characters/`

- `OfficialCharacter.swift` — 4体の公式キャラクターカタログ、表情、presentation、色、固有の motion profile、顔 overlay 座標、既定リグを定義する。
- `OfficialCharacterView.swift` — 公式キャラクターの選択画面。ゲームのキャラクター選択風の 1 枚構成で、左寄りの大きなプレビューに、右上の名前・特徴・表情・サイズ、下部のサムネイル列と音声・Save Pet ボタンを重ねる。
- `OfficialCharacterArtwork.swift` — Asset Catalog の単一公式画像を `NSImage` として読み出す薄い helper。
- `OfficialSpriteArtwork.swift` — キャラクター、animation clip、frame index から baked sprite の asset 名を解決し、画像を読み出す。
- `OfficialSpriteAnimation.swift` — idle、blink、talk、happy、thinking、surprised の clip と補間 frame、FPS、状態から clip を選ぶ timeline、asset 名規則を定義する。
- `OfficialCharacterRenderer.swift` — 公式キャラクターを SwiftUI shape または sprite で描画する。固有 motion profile、表情 offset、瞬き・視線・口・sparkle overlay を共通モーションへ重ねる。

### `Image Rigging/`

- `RigPart.swift` — body、head、hair、左右の目、mouth の part 種別と、rectangle/ellipse、正規化矩形、anchor、z-index を表す。
- `RigDocument.swift` — 画像名、画像サイズ、part 配列を持つ Codable なリグ文書。starter リグと JSON encode/decode を提供する。
- `PartSelectionOverlay.swift` — リグ編集画面上の part 枠、選択、移動、リサイズ、shape 表示を担当する。
- `LayerExtractor.swift` — 原画像から各 part の layer を切り出し、動く部位を背面画像から消す。座標系、色補間、マスク処理もここに集約する。
- `RiggedCharacterRenderer.swift` — 抽出済み layer をキャッシュし、part の anchor と種別に応じて offset、rotation、scale を適用して再構成する。
- `ImageRiggingView.swift` — 画像の open/drop、part 編集、リグ JSON の import/export、プレビュー、読み込みキャラクターの voice/personality 設定、フローティングペット保存をまとめる編集画面。

### `Pet/`

- `PomegranateAppDelegate.swift` — アプリ起動後に画面端ダブルクリック監視を開始する。
- `PomegranatePetController.swift` — 保存済みキャラクターを borderless floating `NSPanel` で表示する。画面端ダブルクリック、全 Space 表示、compact/reader のウインドウサイズ切り替えを管理する。
- `PetCharacterStore.swift` — 公式キャラクターIDまたは読み込み画像+リグを Application Support の `PomegranatePet.json` に保存・復元する。入力欄 draft の UserDefaults 保存も担当する。
- `PetFloatingView.swift` — フローティングペット本体。キャラクター描画、タッチ反応、マイク、brain selector、テキスト入力、生成状態、承認カード、response reader の compact/expanded UI を構成する。承認は compact 表示から直接許可できず、expanded reader で要求全体を確認してから許可する。
- `PetVoiceConversation.swift` — listening → thinking → speaking の会話 lifecycle を統括する。音声またはテキストを受け、設定に応じて Ollama/Codex へ送り、状態・承認・本文・読み上げを同期する。新しいテキスト送信へ切り替えるときは先行 interaction task の終了を待ち、古い返答や終了 callback が新しい turn へ混ざらないようにする。On-device 経路はまず `OllamaSession.sendStreaming` によるパイプライン読み上げ(最初の一文が確定した時点で `PetSpeechOutput.beginStreaming`/`appendStreamedSentence` を呼び読み上げ開始)を試み、一文も発話できないまま失敗した場合のみ既存の非ストリーミング経路(全文受信後に `speak`)へフォールバックする。`VoiceLatencyTracker` で各段階の時刻を記録し、`beginListening` 時に `PetSpeechOutput.warmUpNeuralVoice()` を発火して Neural TTS を事前ロードする。
- `PetSpeechOutput.swift` — 返答を読みやすい短い segment に分割し、Neural TTS の WAV または `AVSpeechSynthesizer` で順に再生する。次 segment の先読みと停止処理も担当し、`CancellationError` に加えて URLSession の `NSURLErrorCancelled` も停止として扱い、キャンセル後にシステム音声へフォールバックしない。分割の共通チューニングは `PetSpeechSegmenter.spokenReplySegments(from:isFirstSpokenText:)`(targetLength 14 / maximumLength 18 / 最初の発話テキストのみ最初の読点まで短縮)で、全文経路(`speak`)とストリーミング経路(`appendStreamedSentence` が受け取った文を再分割して enqueue)の両方が同じ粒度になる。`beginStreaming`/`appendStreamedSentence`/`finishStreaming` で LLM ストリーミングからの逐次読み上げにも対応し、`onPlaybackStarted`/`onFirstAudioReceived` で TTFA 計測用のコールバックを提供する。`warmUpNeuralVoice()`(`NeuralSpeechClient.warmUp()` 経由)は会話開始時の非同期ウォームアップで、サーバー未起動でも失敗を握りつぶし既存の `AVSpeechSynthesizer` フォールバックに影響しない。
- `VoiceLatencyTracker.swift` — ユーザー発話確定から最初の音声再生までの各時刻を記録する `VoiceLatencyTracker`(os.Logger `subsystem: "Pomegranate", category: "VoiceLatency"` へ出力)と、時刻の差分計算・整形のみを行う純粋な `VoiceLatencyReport`/`VoiceLatencyMark` を分離して定義する。
- `PetVoiceProfile.swift` — 公式キャラクター別の voice profile、5つの voice preset、話速、英語 engine 設定、Irodori/Qwen 用 instruction と localhost TTS client を定義する。`NeuralSpeechClient.warmUp()` は会話開始時に Irodori モデルを非同期・失敗握りつぶしでプリロードする fire-and-forget API。
- `VoiceSelectionView.swift` — voice preset のカルーセル、試聴、話速、英語音声 engine、読み込みキャラクターの personality 編集を提供する設定画面。
- `PetResponseReader.swift` — 返答 segment を現在位置が分かる形で表示し、発話に追従してスクロールする compact/expanded reader。

### `Visual Language/`

- `PomegranateDesign.swift` — 共通デザイン基盤。「アンビエント・ハロー」= スモーク調の背景にキャラクターのアクセント色を光源としてにじませる `PomegranateAmbientBackground`(accent 変化はゆっくり色相移動)、スモーク+ザクロ赤アクセントの `PomegranatePalette`、全体 tint 用 `PomegranateBrand.accent`、`AppearanceMode`(`@AppStorage "Pomegranate.AppearanceMode"` で共有)、`AudioLevelMeter` を定義する。3モードすべてがこの背景を共有し、Official のキャラ選択が光源色を変える(`OfficialCharacterView.onAccentChange` 経由)。
- `PomegranateGlassSurface.swift` — macOS 26 の `glassEffect` を弱め(tint なし・細い縁取り・浅い影)に適用する共通 `ViewModifier`。通常 surface と選択可能 tile の2種類を提供する。

### `Assets.xcassets/`

- `Contents.json` — Asset Catalog ルートのメタデータ。
- `AccentColor.colorset/Contents.json` — アプリの accent color 定義。
- `AppIcon.appiconset/Contents.json` — app icon slot の定義。
- `OfficialPome.imageset/`、`OfficialAoi.imageset/`、`OfficialMika.imageset/`、`OfficialHaru.imageset/` — 各公式キャラクターの基準 PNG と `Contents.json`。
- `Official{Pome,Aoi,Mika,Haru}_{idle,blink,talk,happy,thinking,surprised}_N.imageset/` — baked animation frame。各キャラクター33枚、合計132枚の PNG があり、それぞれの imageset に対応する `Contents.json` がある。個々のファイルは `OfficialSpriteAnimation.assetName(...)` の命名規則で参照されるため、rename 時はコードと Asset Catalog を同時に更新する。

### テスト

- `pomegranate/pomegranateTests/pomegranateTests.swift` — Swift Testing による unit/regression test。モーション遅延、Agent routing と localhost 制限、承認キャンセル、Ollama request/fallback/JSON parser、音声 transcript と無音判定、文章分割(先頭 segment 短縮を含む)、ストリーミング文抽出(`OllamaStreamingSentenceExtractor`)、音声レイテンシ計測の集計(`VoiceLatencyReport`/`VoiceLatencyTracker`)、voice profile/TTS routing、リグ JSON と layer 座標、公式キャラクターと sprite timeline を広く検証する。
- `pomegranate/pomegranateUITests/pomegranateUITests.swift` — XCTest の UI test ターゲット。現在は Xcode 生成の起動・性能テスト雛形が中心。
- `pomegranate/pomegranateUITests/pomegranateUITestsLaunchTests.swift` — アプリを起動し、launch screenshot attachment を保存する雛形テスト。

## 変更時の確認事項

- 新しい入力値を直接レンダラーへ渡さず、`TrilobiteInputSnapshot` と `CherryConnection` を経由できるか検討する。
- 意味的な状態を増やす場合は、`MotionState`、`HesitateCore`、`CherryConnection`、Ollama parser/schema、公式 sprite 選択、テストを一緒に確認する。
- 会話経路を変更する場合は、On-device と Codex の両方、キャンセル、空応答、接続失敗、承認保留を確認する。
- Ollama の JSON 抽出は、文字列中の `{}`、複数 JSON、code fence、plain text fallback を壊さない。
- マイクを会話認識が使用中は、周辺音反応側の capture と競合させない。
- 外部接続先の制限、sandbox、承認 UI、データ開示を弱める変更は行わない。
- 公式キャラクターの固定 personality と、読み込みキャラクターの編集可能 personality を混同しない。
- ローカル venv、モデル、ログ、Xcode user state、保存済み pet、個人パスや秘密情報をコミットしない。
- 既存の未コミット変更はユーザーの作業として扱い、依頼と無関係な整形・削除・巻き戻しを行わない。
