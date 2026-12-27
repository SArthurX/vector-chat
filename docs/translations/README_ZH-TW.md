# Vector Chat（指向通訊）

> 本檔為多語系 README 的**主要維護來源**；更新後再同步譯至根目錄 [README.md](../../README.md) 與其他語系版本。

一個以《Cyberpunk 2077》「視線即連線」為靈感的純離線 iOS MVP：結合 Apple Ultra Wideband（`NearbyInteraction`）、`CoreMotion` 重力水平補償、選用 `ARKit` 相機輔助定位，以及加密點對點網路（`MultipeerConnectivity`），讓你**把手機朝向對方即可掃描公開名片並展開 1 對 1 指向聊天**。

**語言版本**：🇺🇸 [English](../../README.md) · 🇹🇼 [繁體中文](README_ZH-TW.md) · 🇯🇵 [日本語](README_JA.md) · 🇫🇷 [Français](README_FR.md) · 🇪🇸 [Español](README_ES.md)

## 📚 文件導覽

- 🎯 [產品願景與技術規格書（`docs/goal.md`）](../goal.md) — 設計目標、MVP 規格、封包協定與 Roadmap
- 🧭 [系統運作流程、實機測試與 CI 指南（`docs/workflow.md`）](../workflow.md) — 時序／流程圖、免費帳號實測、CI 側載打包與 Git 分支規範
- 💼 [產品策略與商業價值分析（`docs/strategy.md`）](../strategy.md) — 產品定位、B2B／社群／商業錨點場景、P0–P2 改進空間與驗證指標
- 🧱 [架構瓶頸與 UX 限制分析（`docs/bottlenecks.md`）](../bottlenecks.md) — 背景限制、大封包阻塞、8 人上限、耗電／NLOS 遮擋與解法優先序

## ✨ 核心功能

- **雙模式 Cyberpunk HUD**
  - **指向掃描器（預設）**：省電日常模式，包含橫向方位羅盤刻度、2m/4m/6m/8m 同心圓雷達、`±18°` 高亮鎖定錐區、姿態遙測徽章、中央進度準星與鎖定觸覺回饋。
  - **AR 相機義眼 HUD（一鍵切換）**：啟動 `ARSCNView` 與 `NISession.setARSession(_:)` 融合定位，將目標鎖定框與浮動名片投影在實景畫面上（Simulator 自動切換為暗色透視虛擬視場）。
- **重力水平傾角補償與模式區分鎖定**
  - `DeviceMotionService` 以 20 Hz 讀取重力向量（`CoreMotion`），透過 `SpatialMath.levelDirection` 將原始 UWB 向量投影回水平世界方向框，消除自然手持傾斜（35°～45°）時的方位畸變。
  - **SCAN 模式（`.horizontal`）** 依補償後的水平方位角與世界俯仰角鎖定；**AR 模式（`.cameraAxis`）** 依原始後置鏡頭軸的 3D 離軸角鎖定。
  - 搭配指數平滑（`alpha = 0.35`）、`18°` 鎖定 / `26°` 釋放遲滯與 `0.25s` 目標切換 dwell 防抖。
- **AR 空間收斂引導**
  - 監聽 `NIAlgorithmConvergence`（`session(_:didUpdateAlgorithmConvergence:for:)`），未收斂時於 AR HUD 顯示中文校準提示（光線不足、水平／垂直掃視不足、移動不足）。
- **公開名片與協定層隱身模式**
  - 可自訂暱稱、頭銜、目前狀態、最多 3 個標籤、簡介、頭像符號與霓虹主色。
  - 開啟**隱身模式**後於協定層停止廣播個資，對方僅見加密匿名訊號且無法發起新對話。
- **純離線 1 對 1 指向文字聊天**
  - 零伺服器、免註冊；每個 Peer 維持獨立加密 `MCSession`，透過 `WirePacket` JSON 封包傳輸。
  - 支援送達回執（`sending` / `delivered` / `failed`）、未讀數、HUD 來訊橫幅、本地通知與本地持久化（每個對象最多 200 則）。
- **內建模擬演練模式（含真實 3D 傾角）**
  - 無 UWB 硬體時自動啟用（含 iOS Simulator），內建 3 位虛擬目標（`V`、`Judy` 與隱身示範目標 `Kira`），提供水平轉向（`-90° ~ +90°`）與傾角（`0° ~ 75°`）滑桿，走與實機相同的重力補償管線，並支援補償 ON/OFF 切換、AR 掃視校準模擬與自動回覆。

## 📱 系統需求

- **Xcode**：16.0 以上
- **iOS**：17.0 以上
- **硬體需求**：實機 UWB 測距需 iPhone 11 或更新機型（U1 / U2 晶片）；Simulator 可透過模擬模式完整體驗
- **Apple 帳號**：使用**免費** Apple Account（Personal Team）即可裝到實機測試，本專案未依賴任何付費 Capability（`vector-chat.entitlements` 為空）

## 🏗️ 系統架構

```text
.
├── .github/workflows/
│   └── ios-ci.yml                       # 自動單元測試與無簽章 IPA 打包
├── docs/
│   ├── goal.md                          # 產品願景與技術規格書
│   ├── workflow.md                      # 運作流程、測試、CI 與 Git 規範
│   ├── strategy.md                      # 產品策略與商業價值分析
│   ├── bottlenecks.md                   # 架構瓶頸與 UX 限制分析
│   └── translations/                    # 多語系 README（單一維護來源：繁中）
│       ├── README_ZH-TW.md              # 繁體中文（主要來源）
│       ├── README_JA.md                 # 日語
│       ├── README_FR.md                 # 法語
│       └── README_ES.md                 # 西班牙語
├── vector-chat/
│   ├── App/
│   │   └── VectorChatApp.swift          # 唯一 @main 入口點（暗色主題）
│   ├── Models/
│   │   ├── UserProfile.swift            # 公開名片與預設頭像／配色
│   │   ├── ChatMessage.swift            # 聊天訊息與送達狀態
│   │   ├── WirePacket.swift             # P2P JSON 封包協定
│   │   └── NearbyPeer.swift             # 附近節點狀態、空間讀值與收斂狀態
│   ├── Core/
│   │   ├── AppLog.swift                 # os.Logger 分類日誌
│   │   ├── SpatialMath.swift            # UWB 座標、傾角補償、平滑濾波與投影
│   │   ├── TargetingEngine.swift        # 模式區分鎖定與遲滯狀態機
│   │   └── LocalStore.swift             # UserDefaults JSON 本地持久化
│   ├── Services/
│   │   ├── PeerTransport.swift          # 多 MCSession 加密 P2P 傳輸
│   │   ├── UWBRangingService.swift      # 多 NISession 測距、收斂監聽與 AR 融合
│   │   ├── DeviceMotionService.swift    # CoreMotion 重力向量服務（20 Hz）
│   │   ├── SimulationService.swift      # Simulator 虛擬目標、傾角模擬與自動回覆
│   │   ├── NotificationService.swift    # 本地通知封裝
│   │   └── VectorChatCoordinator.swift  # 單一狀態來源 (@Observable @MainActor)
│   └── Views/
│       ├── RootHUDView.swift            # 主容器、頂部控制列與來訊橫幅
│       ├── Scanner/
│       │   ├── DirectionalScannerView.swift # 預設科幻準星／雷達掃描器
│       │   └── ARCameraHUDView.swift    # AR 義眼 HUD 與虛擬視場降級
│       ├── Chat/
│       │   ├── ChatRoomView.swift       # 1 對 1 指向聊天介面
│       │   └── ProfileEditorView.swift  # 個人名片編輯與隱身設定
│       └── Components/
│           ├── HUDTheme.swift           # Cyberpunk 色票與通用 HUD 形狀
│           ├── TargetProfileCard.swift  # 鎖定目標掃描名片卡
│           └── NearbyPeerDrawer.swift   # 可展開附近節點列表抽屜
└── vector-chatTests/
    └── vector_chatTests.swift           # Swift Testing 單元測試
```

### `WirePacket` 封包協定

```swift
enum WirePacket: Codable, Equatable, Sendable {
    case discoveryToken(Data)          // 序列化 NIDiscoveryToken
    case profile(UserProfile)          // 公開名片廣播 / 更新
    case stealthState(isStealth: Bool) // 協定層隱身狀態
    case chatMessage(ChatMessage)      // 1 對 1 文字訊息
    case chatAck(messageID: UUID)      // 送達確認回執
}
```

## 🚀 快速開始

1. 使用 Xcode 16+ 開啟 `vector-chat.xcodeproj`。
2. **模擬器**：目標選擇 `iPhone 16`（或任意 iOS 17+/18+ Simulator）按 `Cmd + R`，將自動啟動模擬演練模式。
3. **實機測試（免費 Apple Account）**：將 **Team** 設為你的 **Personal Team**（若 Bundle ID 衝突請改為唯一值），於 iPhone 開啟**開發者模式**，按 `Cmd + R` 安裝後於**設定 > 一般 > VPN 與裝置管理**信任憑證。
4. 依提示授予**本地網路**、**附近互動（UWB）**、**相機**（選用，AR 模式）與**通知**權限。

## 🤖 CI/CD 與無簽章 `.ipa` 打包

[`.github/workflows/ios-ci.yml`](../../.github/workflows/ios-ci.yml) 無須付費 Apple Developer 帳號即可運作：

- **`build-and-test`**（推上 `main`、`feat/**`、`fix/**`、tags `v*` 或開 PR 至 `main` 時自動觸發）：在可用的 iPhone Simulator 上執行 `xcodebuild test -only-testing:vector-chatTests`。
- **`package-unsigned-ipa`**（手動 `workflow_dispatch` 或推 `v*` tag）：以 `Release -sdk iphoneos` 無簽章編譯並上傳 `vector-chat-unsigned.ipa`（保留 30 天 Artifact）。測試者可使用 **Sideloadly**、**AltStore** 或 **SideStore** 搭配免費 Apple Account 簽章側載（7 天需續簽）。

## 🧪 單元測試

測試位於 `vector-chatTests/vector_chatTests.swift`（Swift Testing，`main` 共 14 項測試），涵蓋 `SpatialMath`（角度、雷達夾限、FOV 投影、傾角／翻滾補償往返、重力傾角讀值）、`TargetingEngine`（鎖定斜坡、遲滯防抖、目標切換、距離上限、`.horizontal` vs `.cameraAxis`）、`WirePacket` 編解碼與 `LocalStore` 持久化截斷。

```bash
xcodebuild test \
  -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:vector-chatTests
```

## ⚠️ 已知平台限制

- iOS 進入背景後會暫停 `NISession`，雙方需維持 App 於前景以進行即時 UWB 測距。
- 預設鎖定門檻為 8 公尺（室內 10 公尺內無金屬遮擋時最佳）。
- `MultipeerConnectivity` 同時最多支援 8 個近場連線節點。
- 詳細工程分析與改善優先序見 [`docs/bottlenecks.md`](../bottlenecks.md)。

## 📄 授權條款

GNU General Public License v3.0 (GPL-3.0) — 詳見 [LICENSE](../../LICENSE)。
