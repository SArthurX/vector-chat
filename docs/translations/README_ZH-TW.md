# Vector Chat（指向通訊）— v2

一個以《Cyberpunk 2077》「視線即連線」為靈感的純離線 iOS MVP：結合 Apple Ultra Wideband（`NearbyInteraction`）、選用 `ARKit` 相機輔助定位，以及加密點對點網路（`MultipeerConnectivity`），讓你**把手機朝向對方即可掃描公開名片並展開 1 對 1 指向聊天**。

## 🌐 相關文件

- 🇹🇼 [繁體中文](README_ZH-TW.md)（目前版本）
- 🇺🇸 [English](../../README.md)
- 🎯 [產品願景與 v2 規格書（`docs/goal.md`）](../goal.md)
- 📚 [文件索引（`docs/README.md`）](../README.md)

## ✨ 核心功能

- **雙模式 Cyberpunk HUD**
  - **指向掃描器（預設）**：省電日常模式，包含橫向方位羅盤刻度、2m/4m/6m/8m 同心圓雷達、`±18°` 高亮鎖定錐區、中央進度準星與鎖定觸覺回饋。
  - **AR 相機義眼 HUD（一鍵切換）**：啟動 `ARSCNView` 與 `NISession.setARSession(_:)` 融合定位，將目標鎖定框與浮動名片投影在實景畫面上（Simulator 自動切換為暗色透視虛擬視場）。
- **正確空間座標與遲滯防抖引擎**
  - 嚴格遵循 Apple `NINearbyObject.direction` 右手座標系（`+x` 右、`+y` 上、`-z` 正前方）。
  - 距離與方向指數平滑濾波，搭配 `18°` 鎖定 / `26°` 釋放遲滯與 dwell 目標切換防抖。
- **公開名片與協定層隱身模式**
  - 可自訂暱稱、頭銜、目前狀態、最多 3 個標籤、簡介、頭像符號與霓虹主色。
  - 開啟**隱身模式**後於協定層停止廣播個資，對方僅見加密匿名訊號且無法發起新對話。
- **純離線 1 對 1 指向文字聊天**
  - 零伺服器、免註冊；每個 Peer 維持獨立加密 `MCSession`，透過 `WirePacket` JSON 封包傳輸。
  - 支援送達回執（`sending` / `delivered` / `failed`）、未讀數、HUD 來訊橫幅、本地通知與本地持久化（每個對象最多 200 則）。
- **內建 Simulator 模擬演練模式**
  - 無 UWB 硬體時自動啟用，內建 3 位虛擬目標（`V`、`Judy` 與隱身示範目標 `Kira`）、虛擬轉向滑桿與情境自動回覆。

## 📱 系統需求

- **Xcode**：16.0 以上
- **iOS**：17.0 以上
- **硬體需求**：實機 UWB 測距需 iPhone 11 或更新機型（U1 / U2 晶片）；Simulator 可透過模擬模式完整體驗

## 🏗️ 系統架構

```
vector-chat/
├── App/
│   └── VectorChatApp.swift              # 唯一入口點（暗色主題）
├── Models/
│   ├── UserProfile.swift                # 公開名片與預設頭像/配色
│   ├── ChatMessage.swift                # 聊天訊息與送達狀態
│   ├── WirePacket.swift                 # P2P JSON 封包協定
│   └── NearbyPeer.swift                 # 附近節點狀態與空間讀值
├── Core/
│   ├── AppLog.swift                     # os.Logger 分類日誌
│   ├── SpatialMath.swift                # UWB 座標計算、平滑濾波與投影
│   ├── TargetingEngine.swift            # 純狀態機指向鎖定與遲滯引擎
│   └── LocalStore.swift                 # UserDefaults JSON 本地持久化
├── Services/
│   ├── PeerTransport.swift              # 多 MCSession 加密 P2P 傳輸
│   ├── UWBRangingService.swift          # 多 NISession 測距與 ARSession 融合
│   ├── SimulationService.swift          # Simulator 虛擬目標與自動回覆
│   ├── NotificationService.swift        # 本地通知封裝
│   └── VectorChatCoordinator.swift      # 單一狀態來源 (@Observable @MainActor)
└── Views/
    ├── RootHUDView.swift                # 主容器、頂部控制列與來訊橫幅
    ├── Scanner/
    │   ├── DirectionalScannerView.swift # 預設科幻準星／雷達掃描器
    │   └── ARCameraHUDView.swift        # AR 義眼 HUD 與虛擬視場降級
    ├── Chat/
    │   ├── ChatRoomView.swift           # 1 對 1 指向聊天介面
    │   └── ProfileEditorView.swift      # 個人名片編輯與隱身設定
    └── Components/
        ├── HUDTheme.swift               # Cyberpunk 色票與通用 HUD 形狀
        ├── TargetProfileCard.swift      # 鎖定目標掃描名片卡
        └── NearbyPeerDrawer.swift       # 可展開附近節點列表抽屜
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
2. 實機測試請設定 Development Team；或直接使用 iOS Simulator 啟動（會自動進入模擬模式）。
3. 依提示授予**本地網路**、**附近互動（UWB）**、**相機**（選用，AR 模式）與**通知**權限。

## 🧪 單元測試

測試位於 `vector-chatTests/vector_chatTests.swift`（Swift Testing），涵蓋 `SpatialMath`、`TargetingEngine`（鎖定斜坡、遲滯防抖、目標切換、距離上限）、`WirePacket` 編解碼與 `LocalStore` 持久化截斷。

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

## 📄 授權條款

MIT License — 詳見 [LICENSE](../../LICENSE)。
