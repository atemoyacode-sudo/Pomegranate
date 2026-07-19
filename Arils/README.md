# Arils

画像1枚から、自然に動く2Dキャラクターを生成する macOS 向けエンジン。
Pomegranate(Pome)本体から独立した Swift Package で、`import Arils` だけで使えます。

名前はザクロの果粒(aril)から。

```
画像1枚 ──► 自動Rigging ──► リグ文書+レイヤー ──► モーション生成 ──► Metal描画
            (AutoRigPipeline)  (AvatarRig/Archive)   (MotionController)   (AvatarMetalView)
```

## できること

- **自動Rigging** — 透過PNG、Vision による被写体切り抜き、または画像端からの均一背景色分離から、体・頭・両目・口のレイヤーを自動抽出。目や口の裏の肌、頭の移動元は元画像から拡散・襟色で補完する。首傾げは頭だけでなく胴体へ小さく分配し、首元の相対変形を抑える。被写体を信頼できる形で分離できない場合は、画像全体を誤ってリギングせず失敗とする。
- **自然な Idle Motion** — 呼吸(周期・深さがゆらぐ)、多オクターブノイズによる姿勢ドリフト、確率的な瞬き(二連瞬きあり)、時折の重心移動。単純な周期運動は一切使わない。
- **視線追尾** — ポインタを少し遅れて追い、頭は目より遅くついてくる。動かないカーソルには飽き、たまに目を逸らし、興味を失えば自然に戻る。
- **口同期** — 音量(RMS→dB)で開きを、スペクトル傾斜(高域/低域バランス)で母音形状(い/え ↔ お/う)を推定。TTS の WAV を事前解析するオフライン経路もあり。音声がなければ音節風のプロシージャル口パクにフォールバック。
- **頭を撫でる** — 頭部をドラッグすると、押されて沈み、手の方向に傾き、髪が揺れ、目が細まる。離すと少し弾んで戻る(減衰不足バネ)。
- **自発的なくしゃみ** — 数分に一度(既定 平均240秒、`Configuration.sneezeInterval` で調整・`.infinity` で無効化)、誰も操作していなくても「息を吸って目を閉じ→くしゅんっ(頭が前に振れ髪がばさっ)→余韻」の3段モーションが起こる。`engine.triggerSneeze()` で手動発火も可能。
- **擬似3D** — 首振り(angleX/Y)はパーツ内部だけを放物面状に変位させる `perspectiveShift` で表現。輪郭は動かず内部の顔だけが動くため、「平面が滑っている」ようには見えない。
- **軽量** — 頂点変形は CPU(数百頂点、マイクロ秒オーダー)、描画は Metal で1パス。ウインドウが完全に隠れると描画停止。リギングは1回だけ実行し、`AvatarArchive` で保存・復元。
- **Arils-2D-Quality(2枚画像モード)** — 正面+横向きの2枚を独立にリギングし、`viewTurn`(-1〜1)で正面↔横をクロスフェード。首位置・頭サイズの位置合わせは自動(`QualityViewRegistration`)。横画像は宣言された向きにのみ使い、非対応側は左右反転せず正面を維持する。保存形式は `QualityAvatarArchive`(従来の1枚 `AvatarArchive` と完全互換共存)。Quality は**視点差分**(正面⇄横)のみで、**表情差分**(通常⇄笑顔など)を切り替える機構は未実装(表情バリアントは将来機能)。
- **Quality 2.5D+深度** — 横シルエットの高さ別厚み制約を正面メッシュへ転写したv2リグは、小角度で実3Dヨー/ピッチ回転と透視視差を使う。新規リグは長髪やヴェールの幅を顔の奥行きと誤認しないよう、正面の頭幅と両目間隔で顔層の深度を制限する。左右回転は顔の下半分にわたって首(ピボット行)へ滑らかに減衰する。上下回転は髪を含む横幅由来の深度ではなく、制限した一貫する浅い顔プレートとして頭部全体を動かす。実際の口と首の位置から下端減衰帯を決めるため、目・口の縦間隔と頭頂輪郭がばらばらに動きにくい。どちらも頭と体の継ぎ目は開かない。通常の上下角は最大±6度。大角度では横画像へ滑らかにクロスフェードし、横画像には上下形状の根拠がないためピッチは同時に中立へ減衰する。旧アーカイブはZ=0と従来`perspectiveShift`を維持する。
- **自動振り向き** — 既定で `viewTurn`(左右) / `viewPitch`(上下) は視線ターゲット(ポインタ/外部ターゲット)に連動し、バネで滑らかに向きを変え、中央へ戻る・消えると正面へ戻る(デッドゾーン付き、`QualityTurnModel`)。`automaticTurn = false` で両軸を手動制御に切替可能。
- **同一キャラ判定** — 2枚が同一人物らしいか(色ヒストグラム・シルエット面積・頭幅の類似度)、顔(目・口)をはっきり読み取れているか(`faceReadabilityConfidence`。表情差分の評価ではない)を保守的なヒューリスティックで評価し、日本語の警告文付き `QualityPairAssessment` を返す(断定せず、確認はホスト側に委ねる)。
- **複数被写体の選択** — 1枚に複数キャラが写っている場合、`subjectCandidates(from:)` が連結成分ごとの候補を返し、選んだ1体だけをリギングできる(接触・重なりは無理に分離しない)。

## 使い方

```swift
import Arils

// 初回: 画像から自動リギング(重いのは1回だけ)
let engine = try await CharacterEngine.make(image: cgImage)
try engine.archiveData().write(to: archiveURL)   // 保存しておく

// 2回目以降: アーカイブから即復元
let engine = try CharacterEngine(archiveData: try Data(contentsOf: archiveURL))

// 表示(AppKit)
window.contentView = engine.makeView()
// 表示(SwiftUI)
AvatarView(engine: engine)

// 外部入力
engine.isSpeaking = true                          // 口パク開始(音声なしでも動く)
engine.pushSpeechSamples(pcm, sampleRate: 24_000) // TTS音声を流すと本物の口同期
engine.pushSpeechLevel(level)                     // メーター値しか無い場合
engine.externalGazeTarget = SIMD2(0.3, 0.1)       // カメラの顔位置などを視線目標に
engine.energy = 0.8                               // 元気さ(モーション振幅・呼吸速度)
```

視線(ビュー内ホバー)と撫で(頭部ドラッグ)はビューが自動処理します。

### 2枚画像(Quality)の使い方

```swift
let pipeline = AutoRigPipeline()

// 事前判定(任意): 同一キャラらしいか・顔をはっきり読み取れているかの警告を得る
let assessment = try await pipeline.assessQualityPair(
    front: frontImage, side: sideImage, sideFileName: "side.png"
)
// assessment.warnings をユーザーへ提示して確認を取る

// ビルド(正面+横向き。sideDirection は横画像が向いている方向)
let archive = try await pipeline.makeQualityArchive(
    front: frontImage, side: sideImage,
    sideDirection: .right, sideFileName: "side.png"
)
let engine = try QualityCharacterEngine(archive: archive)
// 既定では視線ターゲットに連動して自動で振り向く。手動制御する場合:
engine.automaticTurn = false
engine.viewTurn = 0.6   // -1...1、宣言された側だけ横顔へクロスフェード
engine.viewPitch = 0.4  // -1...1→最大±6°、正で上(横画像へのブレンド中は中立へ減衰)
QualityAvatarView(engine: engine)  // SwiftUI
```

複数キャラが写った画像は `pipeline.subjectCandidates(from:)` → `makeAvatar(from:selecting:)` で1体を選んでリギングできます。

### デモ

```sh
swift run arils-demo
```

ウインドウにキャラクター画像をドロップ → ホバーで視線、頭をドラッグで撫で、
Speak トグルでプロシージャル口パク、Play audio… で音声ファイル同期。

### ビルドとテスト

```sh
cd Arils
swift build
swift test    # 64テスト(ヘッドレス、GUI不要)
```

## アーキテクチャ

5つのモジュールに分かれ、依存は一方向のみ:

```
                 ┌─────────────┐
                 │  ArilsCore   │  数学・メッシュ・パラメータ語彙(依存なし)
                 └──────┬──────┘
        ┌───────────┼───────────────┐
   ┌────┴────┐ ┌────┴─────┐ ┌───────┴───────┐
   │ ArilsRig │ │ArilsMotion│ │  (ArilsRender) │  RenderはRigにも依存
   └────┬────┘ └────┬─────┘ └───────┬───────┘
        └───────────┼───────────────┘
                 ┌──┴───┐
                 │ Arils │  CharacterEngine(統合ファサード)
                 └──────┘
```

### 各モジュールの責務

| モジュール | 責務 | 主要型 |
|---|---|---|
| `ArilsCore` | 決定論的乱数・ノイズ・バネ・エンベロープ、グリッドメッシュ、パラメータ定義と合成規則 | `SeededRandom` `ValueNoise1D` `SpringDamper` `DeformableMesh` `ParameterID` `ParameterValues` |
| `ArilsRig` | リグ文書(Codable)、変形評価、自動Riggingパイプライン | `AvatarRig` `DeformationOp` `DeformationEvaluator` `AutoRigPipeline` `AvatarArchive` |
| `ArilsMotion` | パラメータを毎フレーム生成するモーション層と髪物理、音声解析 | `MotionController` `MotionInputs` 各`MotionLayer` `SwaySimulator` `LipSyncAnalyzer` |
| `ArilsRender` | Metal メッシュ描画と AppKit ビュー(マウス追跡・省電力) | `MetalAvatarRenderer` `AvatarMetalView` `AvatarRendering` |
| `Arils` | 全体の配線と1オブジェクトAPI | `CharacterEngine` `AvatarView` |

### データの流れ(毎フレーム)

1. `AvatarMetalView` がフレーム毎に `CharacterEngine.parameters(at:)` を呼ぶ
2. `MotionController` が各レイヤー(呼吸→姿勢→瞬き→視線→口→撫で→髪物理)を実行し、`[ParameterID: Float]` を返す
3. `DeformationEvaluator` がリグの `DeformationOp` 列を解釈して頂点座標を計算(純関数)
4. `MetalAvatarRenderer` が頂点をアップロードし、premultiplied alpha で奥から描画

モーション値はすべて「シード+時刻の決定論的関数(+状態バネ)」なので、同じシードと入力列は常に同じアニメーションを再生し、テストで回帰検証できます。

### パラメータ(モーションとリグの契約)

Live2D 準拠の語彙(`angleX/Y/Z`, `eyeLeftOpen`, `mouthOpen`, `mouthForm`, `breath`,
`hairFrontSway`, `touchSquash` など、`StandardParameters.all` 参照)。モーション側は
リグの中身を知らず、リグ側はモーションの発生源を知りません。片方だけの差し替えが可能です。

### 交換できる境界(すべて protocol / データ駆動)

| 差し替えたいもの | 境界 |
|---|---|
| リギングアルゴリズム全体 | `RiggingPipeline` |
| 被写体切り抜き | `SubjectMaskProviding`(アルファ→Vision→画像端からの均一背景色分離の順に試行。全面マスクは既定で使用しない) |
| 顔検出 | `FaceLayoutEstimating`(アニメ用ヒューリスティック主経路+Vision補助を `CompositeFaceEstimator` が調停)。被写体解析は既定256px、顔特徴は既定768pxで再解析し、`FaceLayoutReviewer`が独立した幾何検査と確認理由を返す。`faceLayoutProposal`→ホスト側で確認/補正→`makeAvatar(...faceLayout:)`の経路で手動確定値を注入できる |
| インペイント | 目・口は `HoleFiller`(拡散法)。頭の背面は低周波パレット補修を常設し、`OcclusionInpaintingProviding`を注入すると首元と回転時に露出しうる側面だけを任意のMLバックエンドで上書きできる。側面範囲は固定幅ではなく、`SupportedHeadPose`の最大角・顔深度上限・透視短縮から求めた最大露出量に安全余白を加えて決め、マスク境界が最大姿勢でも頭の下に残る。失敗時は同じ範囲の常設補修へ戻る |
| 変形の種類 | `DeformationOp`(データなので enum ケース追加+評価器対応のみ) |
| 描画バックエンド | `AvatarRendering`(現在は Metal) |
| モーション | `MotionLayer` の追加・削除 |

### Live2D 級への拡張路線

- **キーフォーム変形**: `DeformationOp` に `warpKeyform(parameter:keys:[WarpGrid])` を追加し、パラメータ値で格子をブレンド(現在の手続き的変形と共存可)
- **手動リグ編集**: `AvatarRig` は Codable なので、エディタは JSON を吐くだけでよい
- **パーツ追加**(前髪・後髪の独立レイヤー、腕): `PartKind` は既に予約済み。v1 の自動パイプラインは前髪=頭レイヤー内ワープ、後髪=体側面帯ワープで近似(切り出しの継ぎ目を避けるため)
- **アトラス化・GPU頂点変形**: パーツ数が増えたら `MetalAvatarRenderer` 内部だけで完結する最適化

## Pome への組み込み(組み込み済み)

app ターゲットにローカルパッケージとしてリンク済み。橋渡しは `pomegranate/pomegranate/Aril Bridge/` にあり:

- **リギング画面**: 「Arils」ボタンで自動リギング+プレビュー(Standard)。横顔を追加インポートすると判定シートを経て Quality プレビューへ。複数被写体の候補選択シートあり。Save Pet は構築済みのアーカイブ(Standard の `arilsArchiveData`、Quality の `qualityArchiveData`)を同梱する
- **フローティングペット**: Quality アーカイブ持ちは `QualityArilsPetView`、Standard のみは `ArilsPetView` が描画(Quality 優先)。どちらも `PetVoiceConversation.isSpeaking` / `speechPlaybackEnergy` を口同期へ、タップを `voice.toggle()` へ中継する
- 公式キャラクターと従来ペットは無変更(`Cherry Connection`/`MotionParameters` 経路と併存)

未接続の入力(今後): `TrilobiteEngine` の顔位置 → `engine.externalGazeTarget`、`HesitateCore` の状態 → `engine.energy` の状態連動。

## 3D化ロードマップ

2枚(正面+横向き)から奥行きを推定する Stage A(M1〜M4)は実装済み。設計、実装状況、未実装の Stage B/C は [ROADMAP_3D.md](ROADMAP_3D.md) を参照。

## 姿勢一般化ロードマップ

立ち絵前提を解き、浮遊・座り・バストアップなど一般的な姿勢のイラストへ対応する計画(顔優先推定・`PoseTraits`・手動補正UI)は [ROADMAP_POSE.md](ROADMAP_POSE.md) を参照。未実装。

## 制限(v1)

- 正面〜軽い斜め向きの一人立ち絵を想定(目・口は特徴密度のピーク探索で、少し向きのある絵でも顔中心のずれに追従する)。極端な斜め向き・複数人は未対応
- 浮遊・座りポーズで髪や衣が顔より大きく画面を流れる絵は、頭部矩形が髪に引きずられて目・口の検出が外れやすい(顔優先の推定経路は将来課題)。半透明の薄衣は不透明として切り抜かれる(アルファマッティング未実装)
- 透過背景を推奨。均一色の不透明背景は画像端から自動分離するが、写真・複雑な背景で被写体を分離できない場合は、画像全体を誤ってリギングせず失敗として扱う
- 首のくびれが見えず、目・口のコントラストも弱いバストアップ絵は、誤った顔パーツを作る代わりに顔検出失敗として扱う場合がある
- 前髪・後髪は専用レイヤーではなくワープ近似(継ぎ目のない揺れを優先)
- 腕は体メッシュの側面ワープによる微動のみ(1枚絵からの腕分離は将来課題)
- 口の開閉はスケール変形(開いた口の内側は描かない)。キーフォーム導入で改善予定
- 表情バリアント(通常⇄笑顔など)未対応。Quality の2枚は視点(正面⇄横)専用で、表情の切替は行わない
