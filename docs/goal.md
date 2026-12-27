# Vector Chat（指向通訊）— 產品目標與技術規格

> 建立日期：2026-12-27  
> 適用範圍：Vector Chat（iPhone MVP；正式版號統一透過 Git Tag 標記）

---

## 1. 產品願景

打造接近《Cyberpunk 2077》與科幻電影中**「視線即連線」**的近場互動體驗：當你把裝置朝向對方看或指過去，系統便即時鎖定目標、浮現對方的公開資訊卡，並能一鍵展開指向性交流。

- **專案名稱**：Vector Chat（指向通訊）
- **目前載體**：iPhone（具備 U1 / U2 超寬頻晶片的 iOS 17+ 裝置作為 MVP）
- **核心體驗**：把「搜尋帳號、加好友、打開群組」等繁瑣步驟，濃縮為**指向 → 鎖定 → 讀取名片 → 直接通訊**的直覺空間操作。

---

## 2. 技術前提與邊界

iPhone 上 Apple 的 `NearbyInteraction`（UWB）框架只提供**公分級距離**與**3D 相對方向向量**，不直接承載應用層資料封包。因此本專案的「指向性傳輸」採用以下分工：

| 層級 | 技術 | 職責 |
| --- | --- | --- |
| 空間鎖定層 | `NearbyInteraction` (UWB) + 選用 `ARKit` Camera Assistance | 取得周邊裝置距離與 3D 方向向量（`+x` 右、`+y` 上、`-z` 正前方） |
| 近場傳輸層 | `MultipeerConnectivity` (BLE / Wi-Fi Direct) | **純離線、零伺服器**的點對點加密通道（每個 Peer 獨立 `MCSession`） |
| 指向應用層 | `TargetingEngine` + `WirePacket` (JSON) | 錐角鎖定、防抖遲滯、名片交換、隱身控制與 1 對 1 文字聊天 |

### 已知平台限制
1. **前景限制**：iOS 進入背景後會暫停 `NISession`（UWB 測距），App 需維持於前景以即時更新指向。
2. **有效距離**：UWB 精確測距約在 10 公尺內最佳（MVP 鎖定門檻預設為 8 公尺），金屬遮擋會降低準度。
3. **連線規模**：受限於 `MultipeerConnectivity`，同時最多支援 8 個近場節點。
4. **硬體需求**：實體 UWB 測距需 iPhone 11 或更新機型；Simulator 或不支援 UWB 的裝置會自動進入模擬演練模式以驗證完整互動流程。

---

## 3. MVP 核心功能規格

### 3.1 雙模式視覺 HUD
- **科幻準星／指向掃描器（預設）**：
  - 省電、日常好持握；包含頂部橫向方位羅盤刻度、2D 同心圓距離雷達（2m / 4m / 6m / 8m）、`±18°` 高亮指向掃描扇區與中央鎖定準星進度環。
  - 點按雷達上的光點或展開底部「附近節點」抽屜，亦可手動聚焦檢視目標。
- **AR 相機義眼 HUD（一鍵切換）**：
  - 透過 `ARSCNView` + `ARWorldTrackingConfiguration` 啟動實景相機，並以 `NISession.setARSession(_:)` 啟用 Camera Assistance 融合定位。
  - 將鎖定框與浮動名片徽章投影到真實畫面中的目標方向上；若在 Simulator 或不支援 ARKit 的環境，自動切換為暗色透視虛擬視場。

### 3.2 公開名片與協定層隱身開關
- **公開名片（`UserProfile`）**：使用者可自訂暱稱、頭銜、目前狀態、最多 3 個標籤、簡短簡介、頭像符號與霓虹強調色，儲存於本地。
- **被指向即揭露**：雙方皆開啟 App 且對方未開啟隱身時，指向鎖定即可直接讀取其公開名片。
- **隱身模式（Protocol-level Stealth）**：
  - 開啟後於**協定層**停止廣播個人名片欄位，並主動送出 `.stealthState(isStealth: true)` 封包。
  - 對端僅能看到匿名加密訊號（`隱身訊號`）與空間方位，且不可發起新對話。

### 3.3 指向錐角鎖定引擎（`TargetingEngine`）
- **正確座標系**：嚴格遵循 `NINearbyObject.direction` 的 `-z` 為正前方定義，修復舊版 180° 偏差。
- **手持傾角補償（`CoreMotion`）**：透過 `DeviceMotionService` 即時讀取重力向量，將傾斜持握下的原始 UWB 向量投影回水平世界方向框（`SpatialMath.levelDirection`），消除斜拿看雷達時的方向畸變。
- **依模式區分鎖定判定（`TargetingMode`）**：
  - **SCAN 模式（`.horizontal`）**：依重力水平補償後的水平方位角與真實世界俯仰角判定，手機自然傾斜 35°～45° 仍可穩穩鎖定正前方目標。
  - **AR 模式（`.cameraAxis`）**：依原始裝置鏡頭軸（`rawDirection`）的 3D 離軸角判定，準星對準誰就鎖定誰。
- **AR 空間收斂引導**：實作 `NIAlgorithmConvergence` 監聽，未收斂時於 AR HUD 顯示具體中文校準提示（光線不足、水平/垂直掃視、移動不足）。
- **平滑濾波**：對距離與方向向量做指數平滑與單位正規化，避免 HUD 晃動。
- **遲滯防抖（Hysteresis）**：
  - 進入門檻：離軸角 `≤ 18°`、俯仰角 `≤ 45°`、距離 `≤ 8.0m`，並經過 `0.22s` 鎖定動畫斜坡。
  - 釋放門檻：已鎖定目標偏出 `26°` 或訊號逾時 `1.5s` 才解鎖。
  - 目標切換：新目標需比目前目標居中 `6°` 以上並持續 `0.25s` 才切換。
- **觸覺回饋**：鎖定瞬間觸發 `UIImpactFeedbackGenerator` 中等震動回饋。

### 3.4 即時 1 對 1 指向文字聊天
- 鎖定公開目標後，可從底部掃描名片卡一鍵開啟 `ChatRoomView`。
- 聊天室頂部顯示即時 UWB 距離與方向指示列，離開範圍或斷線時明確提示。
- 支援送達狀態回執（`sending` / `delivered` / `failed`）、未讀計數、本地對話持久化（每對象最多保留 200 則）與清除紀錄。
- 收到新訊息時，若不在該聊天室，會觸發 App 內 HUD 橫幅提醒（點擊直達對話）與本地通知。

### 3.5 Simulator 模擬演練模式
- 內建 3 位虛擬目標（`V`、`Judy` 與隱身示範目標 `Kira`），提供水平轉向滑桿（`-90° ~ +90°`）、**手持傾角滑桿（`0° ~ 75°`）**與 **傾角補償 ON / OFF** 切換，以真實剛體旋轉公式產生傾斜後的原始 UWB 向量與重力向量，直接對比補償前後差異。
- AR 模擬模式內建校準流程：水平掃視累積 `≥ 12°` 或點擊「完成校準」即可進入 `AR CONVERGED`。
- 支援完整體驗：掃描鎖定、遲滯切換、AR 虛擬視場投影、隱身遮蔽與虛擬自動回覆聊天。

---

## 4. 系統架構與封包協定

```
vector-chat/
├── App/
│   └── VectorChatApp.swift              # 唯一 @main 入口點（暗色主題）
├── Models/
│   ├── UserProfile.swift                # 公開名片模型與預設配色/頭像
│   ├── ChatMessage.swift                # 聊天訊息與送達狀態
│   ├── WirePacket.swift                 # P2P JSON 封包協定
│   └── NearbyPeer.swift                 # 附近節點狀態與空間讀值
├── Core/
│   ├── AppLog.swift                     # os.Logger 分類紀錄
│   ├── SpatialMath.swift                # UWB 座標計算、平滑濾波與投影
│   ├── TargetingEngine.swift            # 純狀態機指向鎖定與遲滯引擎
│   └── LocalStore.swift                 # UserDefaults 本地持久化
├── Services/
│   ├── PeerTransport.swift              # 多 MCSession 加密 P2P 傳輸
│   ├── UWBRangingService.swift          # 多 NISession 測距、收斂狀態與 ARSession 融合
│   ├── DeviceMotionService.swift        # CoreMotion 重力向量服務（傾角補償）
│   ├── SimulationService.swift          # Simulator 虛擬目標、傾角模擬與自動回覆
│   ├── NotificationService.swift        # 本地通知封裝
│   └── VectorChatCoordinator.swift      # 單一狀態來源 (@Observable @MainActor)
└── Views/
    ├── RootHUDView.swift                # 主容器與頂部控制列／來訊橫幅
    ├── Scanner/
    │   ├── DirectionalScannerView.swift # 預設科幻準星／雷達掃描器
    │   └── ARCameraHUDView.swift        # AR 相機義眼 HUD 與虛擬視場降級
    ├── Chat/
    │   ├── ChatRoomView.swift           # 1 對 1 指向聊天室
    │   └── ProfileEditorView.swift      # 個人名片編輯與隱身設定
    └── Components/
        ├── HUDTheme.swift               # Cyberpunk 色票與通用 HUD 樣式
        ├── TargetProfileCard.swift      # 鎖定目標掃描名片卡
        └── NearbyPeerDrawer.swift       # 可展開附近節點列表抽屜
```

### `WirePacket` 封包定義
```swift
enum WirePacket: Codable, Sendable {
    case discoveryToken(Data)        // 交換 NSKeyedArchiver 序列化後的 NIDiscoveryToken
    case profile(UserProfile)        // 公開名片廣播 / 更新
    case stealthState(isStealth: Bool) // 協定層隱身切換通知
    case chatMessage(ChatMessage)    // 1 對 1 文字訊息
    case chatAck(messageID: UUID)    // 訊息送達確認回執
}
```

---

## 5. 演進路線（Roadmap）

### Phase 1 — iPhone MVP（目前目標）
- [x] 釐清願景、隱私邊界與純離線 P2P 架構
- [ ] Core：資料模型、`WirePacket`、`SpatialMath`、`TargetingEngine`、`LocalStore`
- [ ] Services：重構 `PeerTransport`、多 Peer `UWBRangingService`（含暫停恢復與 ARSession 融合）、`SimulationService`、`VectorChatCoordinator`
- [ ] 雙模式 Cyberpunk HUD、公開名片卡、隱身切換與 1 對 1 指向聊天
- [ ] 單元測試覆蓋核心數學、鎖定狀態機、封包編解碼與本地儲存

### Phase 2 — 互動擴充與安全強化
- [ ] **Quick Ping 輕互動**：對鎖定目標一鍵發送快速招呼、表情或震動信號
- [ ] **指向傳檔**：像指向版 AirDrop 一樣傳送圖片、連結與名片快照
- [ ] **扇形廣播**：對準特定方向區域內複數目標一次傳送訊息
- [ ] **身分防冒名**：加入裝置金鑰簽章（CryptoKit）驗證名片來源真實性

### Phase 3 — 空間載體延伸
- [ ] 探索 Apple Vision Pro / AR 眼鏡或穿戴式 UWB 節點作為「免手持」的次世代介面
- [ ] 視需求評估混合架構（近場 UWB 識別 + 離線結束後的雲端續聊）
