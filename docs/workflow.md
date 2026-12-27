# Vector Chat — 系統運作流程、實機測試與編譯指南

這份文件整理目前 **Vector Chat（指向通訊）** 的完整程式運作流程，並說明在 **沒有付費 Apple Developer 帳號** 的情況下如何部署測試，以及本機是如何進行編譯與單元測試的。

---

## 1. 整體架構與啟動分流

App 入口為 [VectorChatApp.swift](file:///Users/sx/vector-chat/vector-chat/App/VectorChatApp.swift)，進入 [RootHUDView.swift](file:///Users/sx/vector-chat/vector-chat/Views/RootHUDView.swift) 後於 `.onAppear` 啟動單一狀態核心 [VectorChatCoordinator.swift](file:///Users/sx/vector-chat/vector-chat/Services/VectorChatCoordinator.swift)。

啟動時會檢查 `UWBRangingService.isHardwareSupported`（底層呼叫 `NISession.deviceCapabilities.supportsPreciseDistanceMeasurement`）自動決定模式：

- **實機模式（UWB Live）**：偵測到裝置支援 UWB 時自動啟動 `PeerTransport`、`UWBRangingService` 與 `DeviceMotionService`（20Hz 重力向量）。若為 `DEBUG` 建置，頂部工具列也會顯示「模擬 / 實機」按鈕，方便單機隨時切換演練模式。
- **模擬演練模式（Sim Mode）**：在 iOS Simulator 或不支援 UWB 的裝置上自動啟用 `SimulationService`。

同時會請求本地通知權限，並啟動一個每 `150ms` 執行一次的維護迴圈（`maintenanceTask`），負責更新 `TargetingEngine` 進度並清理已斷線超過 30 秒的舊節點。

---

## 2. 實機 P2P 探索、連線與 UWB 測距握手流程

`PeerTransport`（[PeerTransport.swift](file:///Users/sx/vector-chat/vector-chat/Services/PeerTransport.swift)）負責近場探索與加密傳輸，`UWBRangingService`（[UWBRangingService.swift](file:///Users/sx/vector-chat/vector-chat/Services/UWBRangingService.swift)）負責每對裝置獨立的 UWB 測距會話。

```mermaid
sequenceDiagram
    participant A as Device A (localPeerID 較小)
    participant B as Device B (localPeerID 較大)

    A->>A: startAdvertising + startBrowsing ("vectorchat")
    B->>B: startAdvertising + startBrowsing ("vectorchat")
    Note over A,B: discoveryInfo 攜帶穩定 id 與截斷後暱稱

    A->>B: 判斷 A.id < B.id，發出 invitePeer
    B-->>A: 接受邀請（建立獨立加密 MCSession）
    Note over A,B: 每對裝置獨立 Session，最多 8 個同時連線

    par 連線建立後同步狀態與 Token
        A->>B: WirePacket.stealthState + (非隱身時) .profile
        B->>A: WirePacket.stealthState + (非隱身時) .profile
        A->>B: WirePacket.discoveryToken (NSKeyedArchiver)
        B->>A: WirePacket.discoveryToken (NSKeyedArchiver)
    end

    A->>A: 建立/運行 NISession (支援時啟用 Camera Assistance)
    B->>B: 建立/運行 NISession (支援時啟用 Camera Assistance)
    A<<-->>B: 即時回報 distance / direction / worldPosition
```

### 關鍵設計與恢復機制
- **避免雙向邀請衝突**：一律由字典序較小的一端（`localPeerID < remotePeerID`）發起邀請；邀請冷卻時間為 `5s`、最大重試 `5` 次，連線成功即重置。
- **短暫掉廣播不斷線**：`browser(_:lostPeer:)` 僅移除 `discoveredPeerIDs` 紀錄，不中斷已建立的 `MCSession`。
- **加密要求**：所有 `MCSession` 皆設定 `encryptionPreference: .required`。
- **UWB 暫停與失效恢復**：
  - 進入背景觸發 `sessionWasSuspended` 時會將節點標記為 `.uwbSuspended`；回到前景觸發 `sessionSuspensionEnded` 或 `UIApplication.willEnterForegroundNotification` 時，直接以保存的 `NINearbyPeerConfiguration` 重跑 `session.run(config)`。
  - 若 `NISession` 意外失效（`didInvalidateWith`），在 P2P 仍連線狀態下會延遲 `800ms` 重建並重送 Discovery Token（最多重試 `3` 次）；若是使用者拒絕 UWB 權限（`NIError.Code.userDidNotAllow`），則於 HUD 頂部顯示警告提示。

---

## 3. 空間座標處理、指向鎖定與雙模式 HUD

```mermaid
flowchart TD
    A["UWBRangingService 讀值\n(distance, rawDirection, worldPosition)"] --> B["SpatialMath 平滑濾波\nalpha = 0.35"]
    M["DeviceMotionService / 模擬重力向量"] --> C["重力水平補償 levelDirection\n(補償 ON 時投影回水平世界框)"]
    B --> C
    C --> D["TargetingEngine 模式區分判定\nSCAN: horizontal 方位角 / AR: cameraAxis 3D 離軸角"]
    D --> E{"是否鎖定目標?"}
    E -- "剛鎖定 (0.22s ramp)" --> F["觸發中等震動回饋\n顯示 TargetProfileCard"]
    E -- "掃描中 / 鎖定維持" --> G["更新 HUD 狀態、傾角徽章與進度環"]
    G --> H["SCAN 模式: 羅盤 + 2/4/6/8m 雷達 + ±18° 扇區"]
    G --> I["AR 模式: ARSCNView 投影 + NIAlgorithmConvergence 引導\n(未收斂或模擬器時顯示校準提示與虛擬視場)"]
```

### 指向鎖定參數（[TargetingEngine.swift](file:///Users/sx/vector-chat/vector-chat/Core/TargetingEngine.swift)）
| 參數 | 預設值 | 作用 |
| --- | --- | --- |
| `acquireHalfAngleDegrees` | `18°` | 目標進入準星左右 18° 內開始鎖定 |
| `releaseHalfAngleDegrees` | `26°` | 遲滯防抖，已鎖定目標需偏出 26° 才解鎖 |
| `maxElevationDegrees` | `45°` | 過高或過低的垂直角度不納入鎖定 |
| `maxLockDistance` | `8.0 m` | 超過 8 公尺不觸發自動鎖定 |
| `lockRampSeconds` | `0.22 s` | 鎖定進度環集滿所需時間 |
| `switchAdvantageDegrees` | `6°` | 新目標須比目前目標居中 6° 以上才進入切換評估 |
| `switchDwellSeconds` | `0.25 s` | 切換候選需穩定維持 0.25 秒才接手鎖定 |
| `staleTimeoutSeconds` | `1.5 s` | 空間讀值逾時則不再視為有效目標 |

### 雙模式顯示與收斂引導
- **SCAN 模式（預設）**：[DirectionalScannerView.swift](file:///Users/sx/vector-chat/vector-chat/Views/Scanner/DirectionalScannerView.swift) 呈現頂部方位羅盤刻度條、傾角／補償狀態徽章（`MODE: HORIZONTAL`）、2/4/6/8m 同心圓雷達、`±18°` 掃描扇區與中央鎖定準星環；點按光點或底部 [NearbyPeerDrawer.swift](file:///Users/sx/vector-chat/vector-chat/Views/Components/NearbyPeerDrawer.swift) 可手動聚焦檢視。
- **AR 模式**：[ARCameraHUDView.swift](file:///Users/sx/vector-chat/vector-chat/Views/Scanner/ARCameraHUDView.swift) 在支援 ARKit 的實機上開啟 `ARSCNView` 並透過 `coordinator.attachARSession(_:)` 掛給 `UWBRangingService`：
  - 監聽 `session(_:didUpdateAlgorithmConvergence:for:)`，若狀態為 `.notConverged`，於視場上方顯示中文校準提示（光線不足、水平/垂直掃視不足、移動不足）並將徽章標示為 `CALIBRATING`；收斂後顯示 `AR CONVERGED`。
  - 鎖定與視場降級投影皆使用原始鏡頭軸向量（`rawDirection`），讓鏡頭對準誰就投影並鎖定誰。
  - 若 `NISession.worldTransform(for:)` 已收斂，以 3D `worldPosition` 透過 `view.projectPoint` 投影至畫面（並確認 `camSpace.z < -0.1` 位於鏡頭前方）；未收斂或模擬器時改用 `SpatialMath.fallbackViewportPoint`。
  - 切回 SCAN 或離開畫面時呼叫 `arSession.pause()` 並解除掛載。

---

## 4. 協定層隱身模式流程

切換頂部眼睛圖示或 [ProfileEditorView.swift](file:///Users/sx/vector-chat/vector-chat/Views/Chat/ProfileEditorView.swift) 內的隱身開關時，會呼叫 `coordinator.toggleStealth()`：

1. 狀態寫入 [LocalStore.swift](file:///Users/sx/vector-chat/vector-chat/Core/LocalStore.swift)（`UserDefaults`）。
2. **開啟隱身**：實機模式下廣播 `WirePacket.stealthState(isStealth: true)`，**不再廣播 `UserProfile`**。對端收到後清空該節點的 `profile`，[TargetProfileCard.swift](file:///Users/sx/vector-chat/vector-chat/Views/Components/TargetProfileCard.swift) 改顯示「隱身訊號」且停用開啟對話按鈕。
3. **關閉隱身**：廣播 `WirePacket.stealthState(isStealth: false)` 並補送最新的 `WirePacket.profile(localProfile)`。

---

## 5. 1 對 1 指向聊天與通知流程

1. **發送端**：於 [ChatRoomView.swift](file:///Users/sx/vector-chat/vector-chat/Views/Chat/ChatRoomView.swift) 送出訊息 → `coordinator.sendMessage` 建立 `ChatMessage(deliveryState: .sending)` → 寫入 `LocalStore`（每個對象上限 `200` 則）→ 透過 `PeerTransport` 送出 `.chatMessage`（發送失敗即標記為 `.failed`）。
2. **接收端**：收到 `.chatMessage` 後存入本地紀錄並立即回送 `.chatAck(messageID)`。
   - 若使用者**不在**該對象的 `ChatRoomView`，會累加 `unreadCount`、觸發成功震動回饋、顯示頂部 4 秒自動收合的 `IncomingBanner`（點擊直達對話），並透過 [NotificationService.swift](file:///Users/sx/vector-chat/vector-chat/Services/NotificationService.swift) 發送本地通知（前景時 delegate 回傳 `[]` 避免與 HUD 橫幅重複）。
3. **送達確認**：發送端收到 `.chatAck` 後，將對應訊息更新為 `.delivered` 並寫回本地。

---

## 6. 模擬演練模式流程

在 Simulator 或手動切換模擬模式時，[SimulationService.swift](file:///Users/sx/vector-chat/vector-chat/Services/SimulationService.swift) 會以 `20Hz` 推送 3 位虛擬目標（帶微幅自然晃動）：

- `sim-v`（`V`，距離約 `1.8m`、方位約 `-16°`，公開名片）
- `sim-judy`（`Judy`，距離約 `3.1m`、方位約 `+5°`，公開名片）
- `sim-kira`（`Kira`，距離約 `4.4m`、方位約 `+36°`，隱身示範目標）

拖曳下方 **模擬姿態** 面板中的兩個滑桿時：
- **水平滑桿（`-90° ~ +90°`）**：透過 `SpatialMath.rotateHorizontal` 旋轉各目標相對方向。
- **傾角滑桿（`0° ~ 75°`）**：透過 `SpatialMath.tiltToDeviceFrame` 與 `SpatialMath.gravityVector` 產生真實傾斜後的原始 UWB 向量與對應重力向量，再送進與實機完全相同的 `SpatialMath.levelDirection` 管線。
- **補償 ON / OFF 按鈕**：可即時切換水平補償開關，在雷達上觀察斜拿手機（如 `60°`）時的方位畸變如何被修正；切換到 AR 模式時，也會看到名片隨傾角上下移動，並於水平掃視累積 `≥ 12°`（或點擊「完成校準」）後從 `CALIBRATING` 轉為 `AR CONVERGED`。

對 `V` 或 `Judy` 發送訊息後，會於 `250ms` 回傳送達確認，並於 `1200ms` 回傳情境自動回覆。

---

## 7. 無付費 Apple Developer 帳號測試與本機編譯說明

### 7.1 沒有付費帳號可以裝到實機測試嗎？
**可以。** 本專案用到的框架全部屬於免費帳號可用的標準權限，不需要付費 Apple Developer Program：

- `NearbyInteraction`（UWB 測距）
- `MultipeerConnectivity`（區域 P2P 傳輸）
- `ARKit`（相機輔助與投影）
- `UserNotifications`（**本地**通知，非遠端 APNs）
- 目前 [vector-chat.entitlements](file:///Users/sx/vector-chat/vector-chat/vector-chat.entitlements) 為空字典，未依賴任何付費 Capability。

#### 免費帳號（Personal Team）實機安裝步驟
1. 在 Xcode 登入一般 Apple Account（`Xcode > Settings > Accounts`）。
2. 在 Target `vector-chat` 的 **Signing & Capabilities**：
   - **Team** 選擇你的 `Personal Team`（免費帳號）。
   - 若出現 Bundle ID 衝突，將 `saxon.vector-chat` 改成你自己唯一的 ID（例如 `com.yourname.vector-chat`）。
3. 連接實體 iPhone（需在 iPhone 打開 **設定 > 隱私權與安全性 > 開發者模式**），按 `Cmd + R` 編譯安裝。
4. 首次安裝後在 iPhone **設定 > 一般 > VPN 與裝置管理** 信任該開發者憑證即可啟動。

#### 免費帳號與硬體限制提醒
- **7 天簽章期限**：免費簽章每 7 天需接回 Xcode 重編一次。
- **App 數量上限**：每台裝置最多同時安裝 3 個免費簽章 App。
- **Xcode 與 iOS 版本相容性**：本機目前為 **Xcode 16.0（iOS 18.0 SDK）**。如果你的實機系統版本高於 Xcode 支援的最高版本（例如 iOS 18.x 後續小版本或更新大版本），部署實機前需先升級 Mac 上的 Xcode。
- **單機 vs 雙機**：單台 iPhone 透過 `DEBUG` 建置可點頂部「模擬」鈕體驗完整鎖定、AR 疊加與自動回覆聊天；要測**真實 UWB 距離方向與 P2P 互連**，則需準備至少 **2 台配備 UWB 晶片的 iPhone**（iPhone 11+）並同時安裝開啟 App。

### 7.2 本機開發時的編譯與測試方式
開發期間是直接透過 Xcode 16.0 的指令列工具 `xcodebuild`，對 **iOS Simulator（iPhone 16 / iOS 18.0）** 進行編譯與測試；**Simulator 不需要開發者帳號與程式碼簽章**：

```bash
# Clean build 驗證（檢查是否零錯誤、零警告）
xcodebuild -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,id=94F4FCDC-8926-41C1-8246-3BAA5F67B014' \
  clean build

# 執行核心單元測試（SpatialMath / TargetingEngine / WirePacket / LocalStore）
xcodebuild test -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,id=94F4FCDC-8926-41C1-8246-3BAA5F67B014' \
  -only-testing:vector-chatTests
```

若改在 Xcode GUI 執行，直接打開 `vector-chat.xcodeproj`，目標選 `iPhone 16`（或任意 iOS 17+/18+ Simulator）按 `Cmd + R` 即可啟動模擬演練模式，按 `Cmd + U` 執行測試。

### 7.3 GitHub Actions CI 與免費 Unsigned `.ipa` 打包
專案已內建 [.github/workflows/ios-ci.yml](file:///Users/sx/vector-chat/.github/workflows/ios-ci.yml)（無須付費 Apple Developer 帳號即可運作）：

- **`build-and-test`（每次 push `main` / `feat/**` / `fix/**`、開 PR 或打 `v*` tag 自動觸發）**：在 `macos-15` runner 動態尋找可用的 iPhone Simulator，執行 `xcodebuild test -only-testing:vector-chatTests`（`CODE_SIGNING_ALLOWED=NO`）。
- **`package-unsigned-ipa`（手動觸發 `workflow_dispatch` 或推送 `v*` tag）**：以 `Release -sdk iphoneos` 無簽章編譯並打包成 `vector-chat-unsigned.ipa`（保留 30 天 Artifact）。

#### 沒有付費帳號怎麼把 CI 產出的 `.ipa` 裝進 iPhone？
1. 至 GitHub Actions 下載 `vector-chat-unsigned-ipa` artifact，取得 `vector-chat-unsigned.ipa`。
2. 使用 **Sideloadly**、**AltStore** 或 **SideStore** 填入自己的免費 Apple Account 簽章側載至 iPhone（免裝 Xcode）。
3. 本專案 P2P 連線依據 `serviceType = "vectorchat"` 而非 Bundle ID，因此不同測試者側載時換成各自 Bundle ID 仍可正常 UWB 互連。
4. 同樣受限於免費簽章規範（7 天續簽、單機最多 3 個自簽 App）；未來若升級付費 Apple Developer Program（\$99/年），可直接改接 **Xcode Cloud** 或 **GitHub Actions + Fastlane** 上傳 TestFlight（90 天有效期、免收集 UDID）。

---

## 8. Git 分支與提交規範

### 8.1 分支命名規範
- `main`：穩定整合主線，保持可編譯與通過單元測試，不直接提交半成品。
- `feat/<topic>`：新功能開發（例：`feat/phase2-interactions`）。
- `fix/<topic>`：錯誤修復。
- `refactor/<topic>`：重構（不改變外部行為）。
- `ci/<topic>`：CI/CD 工作流程與自動化設定（例：`ci/github-actions-ios`）。
- `docs/<topic>`：文件新增或更新。
- `test/<topic>`：測試新增或修正。

### 8.2 Commit 規範
- 採用 **Conventional Commits** 格式：`feat(...)`、`fix(...)`、`refactor(...)`、`docs(...)`、`test(...)`（範圍可視需要省略）。
- 依功能／關注點拆分獨立 commit，每個 commit 只承載一項完整且獨立的邏輯變更，避免將多項不相關改動混在單一 commit 中。
- 提交前確認工作區狀態，避免誤加未追蹤的暫存檔、憑證檔或 IDE 個人設定檔。

### 8.3 整合流程
1. 從最新的 `main` 切出對應前綴的短週期工作分支。
2. 完成開發後，將分支 rebase 至最新 `main` 並解決衝突。
3. 確認 `xcodebuild` 編譯成功並通過單元測試後再合入 `main`。
4. 合併完成後刪除已合入的工作分支，保持分支清單整潔。

### 8.4 Release Tag 規範
- 正式版號統一透過語意化 Git Tag（例如 `v0.1.0`、`v1.0.0`）在 `main` 上標記，**不在文件標題或內文硬寫版號**。
- 推送 `v*` tag 時會自動觸發 `.github/workflows/ios-ci.yml` 執行單元測試並打包 Unsigned `.ipa` Artifact。

### 8.5 多語系 README 維護慣例
- 以 `docs/translations/README_ZH-TW.md` 作為單一主要維護來源；更新繁中版後，再同步譯至根目錄 `README.md` 與 `docs/translations/README_JA.md`、`README_FR.md`、`README_ES.md`。
