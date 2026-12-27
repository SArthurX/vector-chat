# Vector Chat — UWB 指向性コミュニケーション

> このドキュメントは [繁體中文版（`README_ZH-TW.md`）](README_ZH-TW.md) を正本とする日本語訳です。

『Cyberpunk 2077』の「視線を向けるだけで繋がる」体験に着想を得た、完全オフラインの iOS MVP です。Apple Ultra Wideband（`NearbyInteraction`）、`CoreMotion` による重力水平補正、任意の `ARKit` カメラ補助、および暗号化 P2P 通信（`MultipeerConnectivity`）を組み合わせ、**スマートフォンを相手に向けるだけで公開プロフィールをスキャンし、1 対 1 のチャットを開始**できます。

**言語**：🇺🇸 [English](../../README.md) · 🇹🇼 [繁體中文](README_ZH-TW.md) · 🇯🇵 [日本語](README_JA.md) · 🇫🇷 [Français](README_FR.md) · 🇪🇸 [Español](README_ES.md)

## 📚 ドキュメント

- 🎯 [プロダクトビジョンと技術仕様（`docs/goal.md`）](../goal.md) — 設計目標、MVP 仕様、通信プロトコル、ロードマップ
- 🧭 [動作フロー・実機テスト・CI ガイド（`docs/workflow.md`）](../workflow.md) — シーケンス図／フロー図、無料アカウントでの実機検証、CI サイドロード手順、Git ブランチ規約
- 💼 [プロダクト戦略と事業性評価（`docs/strategy.md`）](../strategy.md) — ポジショニング、B2B／コミュニティ／アンカー活用シーン、改善項目、検証指標
- 🧱 [アーキテクチャのボトルネックと UX 分析（`docs/bottlenecks.md`）](../bottlenecks.md) — バックグラウンド制約、大容量ペイロード、8 台上限、電力／NLOS 遮蔽と改善優先順位

## ✨ 主な機能

- **デュアルモード Cyberpunk HUD**
  - **指向性スキャナー（デフォルト）**：省電力の通常モード。方位コンパスバー、2m/4m/6m/8m レーダーリング、`±18°` ロックコーン、姿勢テレメトリバッジ、ロック進行レティクル、触覚フィードバックを備えます。
  - **AR カメラ HUD（ワンタップ切替）**：`ARSCNView` と `NISession.setARSession(_:)` を連携させ、実際のカメラ映像上にロック枠とプロフィールバッジを投影します（Simulator では仮想パースペクティブグリッドに自動フォールバック）。
- **重力水平チルト補正とモード別ロック判定**
  - `DeviceMotionService` が 20 Hz で重力ベクトル（`CoreMotion`）を取得し、`SpatialMath.levelDirection` で生 UWB ベクトルを水平座標系へ投影して、端末を自然に傾けて持った際（35°〜45°）の方位歪みを解消します。
  - **SCAN モード（`.horizontal`）** は補正後の水平方位角と仰俯角でロックし、**AR モード（`.cameraAxis`）** は背面カメラ軸に対する 3D オフアクシス角でロックします。
  - 指数平滑（`alpha = 0.35`）、`18°` 捕捉 / `26°` 解除ヒステリシス、`0.25s` 切替 dwell によりブレを抑制します。
- **AR 空間収束ガイダンス**
  - `NIAlgorithmConvergence`（`session(_:didUpdateAlgorithmConvergence:for:)`）を監視し、未収束時にキャリブレーション案内（光量不足、水平／垂直スウィープ不足、移動不足）を AR HUD 上に表示します。
- **公開プロフィールとプロトコル層のステルスモード**
  - ニックネーム、肩書、ステータス、最大 3 個のタグ、自己紹介、アイコン、ネオンアクセントカラーをカスタマイズ可能。
  - **ステルスモード**を有効にするとプロトコル層でプロフィール送信を停止し、相手側には暗号化された匿名シグナルのみが表示され、新規チャット開始を無効化します。
- **完全オフライン 1 対 1 チャット**
  - サーバー不要・アカウント登録不要。ピアごとに独立した暗号化 `MCSession` を張り、`WirePacket` JSON で送受信します。
  - 到達確認（`sending` / `delivered` / `failed`）、未読バッジ、HUD 受信バナー、ローカル通知、ローカル保存（相手ごとに最大 200 件）に対応。
- **シミュレーションモード（実 3D チルト対応）**
  - UWB 非対応端末（iOS Simulator を含む）では自動有効化。3 体の仮想ノード（`V`、`Judy`、ステルスノード `Kira`）、水平（`-90° ~ +90°`）と傾角（`0° ~ 75°`）スライダー、補正 ON/OFF 切替、AR キャリブレーション模擬、自動返信チャットを備えます。

## 📱 動作要件

- **Xcode**：16.0 以降
- **iOS**：17.0 以降
- **ハードウェア**：実機 UWB 測距には iPhone 11 以降（U1 / U2 チップ）が必要。Simulator ではシミュレーションモードで体験可能
- **Apple アカウント**：**無料**の Apple Account（Personal Team）で実機テスト可能（`vector-chat.entitlements` は空で、有料 Capability 不要）

## 🏗️ アーキテクチャ

```text
.
├── .github/workflows/
│   └── ios-ci.yml                       # 自動ユニットテスト＆未署名 IPA パッケージ化
├── docs/
│   ├── goal.md                          # プロダクトビジョンと技術仕様
│   ├── workflow.md                      # 動作フロー・テスト・CI・Git 規約
│   ├── strategy.md                      # 戦略と事業性評価
│   ├── bottlenecks.md                   # ボトルネックと UX 分析
│   └── translations/                    # 多言語 README（正本：繁體中文）
│       ├── README_ZH-TW.md              # 繁体字中国語（正本）
│       ├── README_JA.md                 # 日本語
│       ├── README_FR.md                 # フランス語
│       └── README_ES.md                 # スペイン語
├── vector-chat/
│   ├── App/
│   │   └── VectorChatApp.swift          # エントリーポイント（ダークテーマ）
│   ├── Models/
│   │   ├── UserProfile.swift            # 公開プロフィールとプリセット
│   │   ├── ChatMessage.swift            # メッセージと送信状態
│   │   ├── WirePacket.swift             # P2P JSON パケット定義
│   │   └── NearbyPeer.swift             # 近接ピア状態・空間値・収束状態
│   ├── Core/
│   │   ├── AppLog.swift                 # os.Logger ログチャネル
│   │   ├── SpatialMath.swift            # UWB 座標計算・チルト補正・平滑化・投影
│   │   ├── TargetingEngine.swift        # モード別ロック＆ヒステリシス状態機械
│   │   └── LocalStore.swift             # UserDefaults JSON 永続化
│   ├── Services/
│   │   ├── PeerTransport.swift          # マルチ MCSession 暗号化 P2P 転送
│   │   ├── UWBRangingService.swift      # マルチ NISession 測距・収束監視・AR 連携
│   │   ├── DeviceMotionService.swift    # CoreMotion 重力ベクトル取得（20 Hz）
│   │   ├── SimulationService.swift      # 仮想ターゲット・チルト模擬・自動返信
│   │   ├── NotificationService.swift    # ローカル通知ラッパー
│   │   └── VectorChatCoordinator.swift  # 単一状態ソース (@Observable @MainActor)
│   └── Views/
│       ├── RootHUDView.swift            # メインコンテナ・上部バー・受信バナー
│       ├── Scanner/
│       │   ├── DirectionalScannerView.swift # デフォルトのレーダースキャナー HUD
│       │   └── ARCameraHUDView.swift    # AR カメラ HUD と仮想ビュー
│       ├── Chat/
│       │   ├── ChatRoomView.swift       # 1 対 1 チャット画面
│       │   └── ProfileEditorView.swift  # プロフィール＆ステルス設定
│       └── Components/
│           ├── HUDTheme.swift           # Cyberpunk カラー＆共通シェイプ
│           ├── TargetProfileCard.swift  # ロック対象のプロフィールカード
│           └── NearbyPeerDrawer.swift   # 近接ノード一覧ドロワー
└── vector-chatTests/
    └── vector_chatTests.swift           # Swift Testing ユニットテスト
```

### `WirePacket` プロトコル

```swift
enum WirePacket: Codable, Equatable, Sendable {
    case discoveryToken(Data)          // シリアライズ済み NIDiscoveryToken
    case profile(UserProfile)          // 公開プロフィール送信／更新
    case stealthState(isStealth: Bool) // プロトコル層ステルス状態
    case chatMessage(ChatMessage)      // 1 対 1 テキストメッセージ
    case chatAck(messageID: UUID)      // 到達確認 ACK
}
```

## 🚀 クイックスタート

1. Xcode 16+ で `vector-chat.xcodeproj` を開きます。
2. **シミュレーター**：`iPhone 16`（または任意の iOS 17+/18+ Simulator）を選んで `Cmd + R` を押すと、シミュレーションモードが自動起動します。
3. **実機テスト（無料 Apple Account）**：**Team** を **Personal Team** に変更し（競合する場合は Bundle ID を一意の値に変更）、iPhone の**デベロッパモード**を有効化して `Cmd + R` でインストール後、**設定 > 一般 > VPN とデバイス管理** で証明書を信頼します。
4. 指示に従い、**ローカルネットワーク**、**近くとのやり取り（UWB）**、**カメラ**（AR モード用・任意）、**通知** の権限を許可します。

## 🤖 CI/CD と未署名 `.ipa` の作成

[`.github/workflows/ios-ci.yml`](../../.github/workflows/ios-ci.yml) は有料 Apple Developer プログラムなしで動作します。

- **`build-and-test`**（`main` / `feat/**` / `fix/**` への push、`v*` tag、`main` への PR で自動実行）：利用可能な iPhone Simulator 上で `xcodebuild test -only-testing:vector-chatTests` を実行します。
- **`package-unsigned-ipa`**（手動 `workflow_dispatch` または `v*` tag）：`Release -sdk iphoneos` で未署名ビルドし、`vector-chat-unsigned.ipa` を Artifact として 30 日間保存します。**Sideloadly**・**AltStore**・**SideStore** と無料 Apple Account でサイドロード可能です（7 日ごとの再署名が必要）。

## 🧪 ユニットテスト

テストは `vector-chatTests/vector_chatTests.swift`（Swift Testing、`main` 上で 14 件）にあり、`SpatialMath`、`TargetingEngine`、`WirePacket` の往復シリアライズ、`LocalStore` の永続化・上限切り詰めを検証します。

```bash
xcodebuild test \
  -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:vector-chatTests
```

## ⚠️ 既知のプラットフォーム制約

- iOS ではバックグラウンド移行時に `NISession` が一時停止されるため、リアルタイム UWB 測距中は双方でアプリをフォアグラウンドに保つ必要があります。
- デフォルトのロック上限距離は 8 m です（屋内 10 m 以内・金属遮蔽なしが最適）。
- `MultipeerConnectivity` の同時接続数は最大 8 ノードです。
- 詳しい技術課題と改善優先順位は [`docs/bottlenecks.md`](../bottlenecks.md) を参照してください。

## 📄 ライセンス

GNU General Public License v3.0 (GPL-3.0) — 詳細は [LICENSE](../../LICENSE) をご覧ください。
