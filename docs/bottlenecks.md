# Vector Chat v2 架構瓶頸、UX 限制與工程解法分析

> 本文件基於目前隔離工作區內的實際程式碼與 iOS 平台限制進行盤點，聚焦於**直接降低使用者體驗（UX）的系統瓶頸**與**可落地的工程改善方案**。所有程式碼位置與行號均對應本專案當前實作。

---

## 1. 瓶頸總覽矩陣

| 編號 | 瓶頸主題 | 嚴重度 | 對 UX 的核心影響 | 目前程式位置／平台限制 | 可落地解法（摘要） |
| :--- | :--- | :---: | :--- | :--- | :--- |
| **B1** | 鎖屏／進背景即失效 | 🔴 P0 | 手機放口袋或切 App 數秒內即失聯、收不到訊息與靠近提醒，須重新手動開啟與重連 | `UWBRangingService.swift`（L207–L240）、`PeerTransport.swift`（L290–L299）、`Info.plist`（缺少 `UIBackgroundModes`）、`VectorChatApp.swift` / `RootHUDView.swift`（未監聽 `scenePhase`） | **BLE 背景探索＋本地通知喚醒 → 進前景升級 UWB + MC**；搭配 `vectorchat://` Deep Link 導回指定對話 |
| **B2** | 人數上限（8 人）與 Full-Mesh 崩潰 | 🔴 P0 | 展會／派對 30+ 人環境下，「先到先佔」塞滿 8 條連線，錯失眼前最近且想交談的目標 | `PeerTransport.swift`（L7 `maxConnectedPeers = 8`、L184–L250 發現即連線、L17 一人一 `MCSession`）、`UWBRangingService.swift`（L19 一人一 `NISession`） | BLE RSSI **Top-K 過濾 + Lazy Connect（按需升級）+ LRU／距離加權淘汰** |
| **B3** | 耗電、熱節流與 NLOS 方向遺失 | 🟠 P1 | 長時間掃描發燙掉電；手機放口袋、隔人體或目標背對造成 `direction == nil` 時雷達點消失或方向凍結，誤判對方離線 | `ARCameraHUDView.swift`（L319–L385）、`DeviceMotionService.swift`（L10–L33）、`VectorChatCoordinator.swift`（L311–L321、L500–L537）、`TargetingEngine.swift`（L75–L87）、`DirectionalScannerView.swift`（L103–L105） | **距離光環（Distance-only Ring）**降級 UI、獨立方向新鮮度、依 `thermalState`／電量動態降頻、靜置自動退出 AR |
| **B4** | 大封包傳輸與 Head-of-Line Blocking | 🟠 P1 | 未來加入圖片／語音／名片檔後，JSON+Base64 造成 ~33% 膨脹、主執行緒尖峰與記憶體暴漲，並阻塞 `discoveryToken` / `chatAck` / `stealthState` 控制封包 | `WirePacket.swift`（L3–L21）、`ChatMessage.swift`（L3–L32）、`PeerTransport.swift`（L95–L108 `.reliable` 單通道、L306–L315 主執行緒解碼、L318–L339 stream/resource 空實作） | **控制與資料通道分離**：圖片／檔案改走 `MCSession.sendResource`＋縮圖，語音走 `startStream`；解碼移出 `@MainActor` |
| **B5** | 本地儲存全量 JSON 序列化 | 🟡 P2 | 對話與聯絡人累積後，每次收發或標記已讀都重寫整包 `UserDefaults`，造成啟動變慢、主執行緒卡頓與寫入放大 | `LocalStore.swift`（L4、L62–L84）、`VectorChatCoordinator.swift`（L594–L612） | 遷往 **SQLite（GRDB）或 SwiftData**，訊息分頁查詢；媒體檔獨立存放於 `Application Support/Media/` |
| **B6** | 跨平台互通受限（僅 iOS） | 🟡 P2 | Android 使用者完全無法被發現、測距或聊天，產品在真實社交場合的可用覆蓋率折半 | `PeerTransport.swift`（Apple 專有 `MultipeerConnectivity`）、`UWBRangingService.swift`（L66–L79 `NSKeyedArchiver` 封裝 `NIDiscoveryToken`） | **BLE GATT OOB 交換標準化 FiRa UWB 參數**＋Wi-Fi Direct / LAN 資料層抽象 |
| **B7** | 離開 10m 無法續聊 | 🟡 P2 | 社交交換完名片或聊一半走開超過 8–10m，30 秒後 peer 直接從列表消失，對話被迫中斷 | `TargetingEngine.swift`（L14 `maxLockDistance = 8.0`）、`DirectionalScannerView.swift`（L6 `maxRadarRange = 8.0`）、`VectorChatCoordinator.swift`（L584–L592 30s 清除） | **近場相遇建立信任金鑰 → 選擇性 E2EE 雲端中繼**（離線匿名維持預設，僅好友／雙向同意者續聊） |

---

## 2. 鎖屏／進背景即失效（最嚴重 UX 痛點）

### 2.1 目前實作與 iOS 平台限制深度解析

目前專案在背景生命週期上幾乎處於「一進背景即失聯」狀態：

1. **`NISession` 背景暫停與失效（系統強制）**
   - 在 iOS 上，Phone-to-Phone 的 `NINearbyPeerConfiguration`（`UWBRangingService.swift` L87–L96）**不允許在背景或鎖屏狀態持續進行 UWB 測距**。一旦 App 離開前景，系統會立即觸發 `sessionWasSuspended(_:)`（L207–L212），將該節點標記為 `.uwbSuspended`。
   - 雖然 `UWBRangingService.swift` 已實作 `sessionSuspensionEnded(_:)`（L214–L222）與 `UIApplication.willEnterForegroundNotification` 監聽（L34–L42、L143–L157）嘗試重跑 `session.run(config)`，但若在背景停留過久或系統回收硬體資源，會進入 `session(_:didInvalidateWith:)`（L224–L240）。此時 `VectorChatCoordinator.swift`（L452–L466）雖然會在 800ms 後嘗試最多 3 次重新交換 token，但**前提是底層 `MCSession` 仍活著**——而背景中這通常已不成立。
2. **`MCSession` 與 Bonjour 背景斷線**
   - `PeerTransport.swift` 使用 `MCNearbyServiceAdvertiser` / `MCNearbyServiceBrowser`（L46–L59）與 `MCSession`（L134）。iOS 進背景數秒後即會暫停 Bonjour 廣播／掃描並回收 AWDL/TCP Socket，最終觸發 `session(_:peer:didChange: .notConnected)`（L290–L299），連純文字訊息都無法在鎖屏時送達。
3. **缺少背景模式與 `scenePhase` 主動管理**
   - `vector-chat/Info.plist`（L5–L20）僅宣告了 `CFBundleURLTypes`（`vectorchat`）與 `NSBonjourServices`（`_vectorchat._tcp`、`_vectorchat._udp`）。
   - `vector-chat.xcodeproj/project.pbxproj`（L417–L425、L453–L461）已宣告 `INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription`，但**並未宣告 `UIBackgroundModes`**（缺少 `bluetooth-central`、`bluetooth-peripheral`）。
   - `VectorChatApp.swift`（L1–L11）與 `RootHUDView.swift`（L1–L243）皆未監聽 `@Environment(\.scenePhase)`，進背景時不會主動暫停 `ARSession`、`DeviceMotionService` 或 `150ms` `maintenanceTask`（`VectorChatCoordinator.swift` L311–L321）。
4. **通知與背景喚醒落差**
   - `NotificationService.swift`（L41–L44）在前景回傳 `completionHandler([])` 以避免與 HUD Banner 重複，但 `VectorChatCoordinator.swift`（L637）在收到訊息時仍會發送本地通知，且目前 `userInfo` 帶了 `peerID`（`NotificationService.swift` L27）卻未實作 `didReceive response` 點擊跳轉對應聊天室。

### 2.2 可落地分層架構：BLE 背景探索＋通知喚醒 → 前景升級 UWB + MC

```mermaid
flowchart LR
    subgraph BG["背景 / 鎖屏模式（低功耗）"]
        BLE["CoreBluetooth Central & Peripheral<br/>(UIBackgroundModes: bluetooth-central / peripheral)"]
        GATT["GATT 短訊息 / 呼叫特徵值<br/>(匿名 Rotating ID + 密文提示)"]
        LN["UNUserNotificationCenter<br/>本地通知 + vectorchat://chat/{peerID}"]
        BLE --> GATT --> LN
    end

    subgraph FG["前景模式（高精度）"]
        MC["MultipeerConnectivity<br/>(交換 NIDiscoveryToken + 聊天/資料)"]
        UWB["NearbyInteraction (NISession)<br/>(距離 + 方向 + 可選 AR 輔助)"]
        HUD["Scanner / AR HUD<br/>自動聚焦通知來源 peer"]
        MC --> UWB --> HUD
    end

    LN -->|"使用者點擊通知喚醒 App"| FG
    FG -->|"scenePhase == .background<br/>釋放 AR/UWB/MC，保留 BLE"| BG
```

關鍵實作細節：
- **啟用 `UIBackgroundModes`**：在 `Info.plist` 加入 `bluetooth-central` 與 `bluetooth-peripheral`（沿用既有的 `NSBluetoothAlwaysUsageDescription`）。
- **精簡 BLE 廣播封包**：僅攜帶**輪換式匿名短 ID**（防追蹤，兼顧既有隱身模式設計）與可選的「呼叫旗標／加密訊息摘要」。
- **GATT 輕量收發**：背景狀態下透過 BLE Characteristic 傳遞小型文字提醒或「有人想找你聊」的 knock 封包，避免依賴背景即斷的 `MCSession`。
- **一鍵升級路徑**：使用者點擊本地通知後透過 `vectorchat://` Deep Link 開啟 App，直接進入前景並**只針對該目標 `peerID`** 建立 `MCSession` 與 `NISession`（與第 4 節的 Lazy Connect 自然整合）。
- **前景／背景明確切換**：在 `VectorChatApp` 或 `RootHUDView` 監聽 `scenePhase`，進入 `.background` 時立即停止 `ARSession`、`DeviceMotionService`、`maintenanceTask` 與無用 `NISession`，避免系統因 CPU／熱耗過高直接終止程序（Jetsam / Watchdog）。

### 2.3 補充比較：Phone-to-Phone vs. 第三方 MFi／FiRa UWB 配件背景測距

| 比較項目 | 手機對手機（`NINearbyPeerConfiguration`） | 第三方 MFi／FiRa UWB 配件（`NINearbyAccessoryConfiguration`） |
| :--- | :--- | :--- |
| 背景測距能力 | **不支援**（鎖屏／進背景即觸發 `sessionWasSuspended`） | 搭配專屬硬體與 BLE 背景模式（支援 `isExtendedDistanceMeasurementEnabled` 等能力及 Apple 認證流程）可支援更完整的背景互動／喚醒 |
| 目前專案適用度 | 現況即採用此方案（`UWBRangingService.swift` L87） | 若未來推出「Vector Badge 實體徽章／展會胸牌」，可作為高階 B2B 方案突破 iOS 背景限制 |
| 成本與門檻 | 零額外硬體、純軟體即可發布 | 需 MFi 認證／FiRa 晶片開發與硬體供應鏈成本 |

---

## 3. 大封包傳輸與 Head-of-Line Blocking

### 3.1 目前程式碼瓶頸分析

目前 `ChatMessage.swift`（L3–L32）僅包含純文字欄位 `text: String`，但傳輸層 `WirePacket.swift`（L3–L21）與 `PeerTransport.swift` 採用了**單一 JSON Reliable 通道**設計：

- 所有封包（控制面與資料面）共用同一條 `MCSession` 呼叫 `session.send(data, toPeers: [targetMCPeer], with: .reliable)`（`PeerTransport.swift` L95–L108）。
- 序列化與反序列化皆為 `JSONEncoder` / `JSONDecoder`（`WirePacket.swift` L10–L20），且接收端 `session(_:didReceive:fromPeer:)`（`PeerTransport.swift` L306–L315）直接將 `WirePacket.decode(data)` 包進 `Task { @MainActor }`，在**主執行緒**執行整包解析。
- `PeerTransport.swift` L318–L339 已預留 `didReceive stream`、`didStartReceivingResourceWithName`、`didFinishReceivingResourceWithName` delegate，但目前全數為空實作。

若後續導入圖片、語音訊息或高清個人頭像，現有設計將立刻觸發三個嚴重問題：
1. **Base64 膨脹（~33%）**：二進位圖片／音訊放進 `Codable` JSON 的 `Data` 欄位會被預設編成 Base64 字串，例如 3 MB 圖片膨脹至 ~4 MB；加上 JSON escaping，無線頻寬與電量成本顯著增加。
2. **記憶體峰值倍增與主執行緒卡頓**：傳送端同時持有「原始檔 Data → Base64 JSON Data → `MCSession` 發送緩衝區」；接收端則在記憶體收齊完整 `Data` 後才在 `@MainActor` 執行 `JSONDecoder.decode`，多張圖片併發時極易造成掉幀甚至 Jetsam OOM。
3. **Head-of-Line Blocking（隊頭阻塞）**：`.reliable` 保證嚴格順序傳送。若一張 4 MB 圖片正在排隊重傳，同一個 `MCSession` 內的低延遲關鍵控制封包——包括 `.discoveryToken`、`.stealthState`、`.chatAck`（`WirePacket.swift` L4–L8）——將全部被卡在後面，導致使用者看到「隱身模式按了沒反應」、「已讀打勾延遲數秒」或「UWB 重連超時」。

### 3.2 可落地解法：控制面與資料面分離＋串流分塊

1. **將 `WirePacket` 限定為小型控制與文字封包**
   - 保留 `session.send(..., with: .reliable)` 僅處理 `< 16 KB` 的 `.discoveryToken`、`.profile`、`.stealthState`、純文字 `.chatMessage` 與 `.chatAck`。
   - **壓縮縮圖優先**：傳圖時先在 `WirePacket` 送出一張輕量縮圖（例如 WebP/HEIC 160px、`≤ 8 KB`）與檔案 metadata（`attachmentID`、`mimeType`、`byteSize`、`sha256`），讓聊天室能「秒開預覽」。
2. **大檔案改用 `MCSession.sendResource(at:withName:toPeer:)`**
   - 實作 `PeerTransport.swift` L325–L339 已預留的 `didStartReceivingResourceWithName` / `didFinishReceivingResourceWithName` delegate。
   - `sendResource` 直接從磁碟串流分塊傳輸（避免全量載入 RAM），並原生回傳 `Progress` 物件驅動聊天室上傳／下載進度條與取消按鈕；完成後直接將 `localURL` 搬移至 App 獨立媒體目錄（`Application Support/Media/`），不進記憶體、不進 `UserDefaults`。
3. **語音／即時音訊改用 `MCSession.startStream(withName:toPeer:)`**
   - 實作 `PeerTransport.swift` L318–L323 已預留的 `didReceive stream`，搭配背景 `DispatchQueue` 處理 `InputStream` / `OutputStream` 讀寫，達成低延遲串流而不阻塞控制封包。
4. **反序列化移出 `@MainActor`**
   - 在 `PeerTransport.swift` L306–L315 中，先於非主執行緒（`session` 回呼背景執行緒）完成 `WirePacket.decode(data)`，再將解析後的 `Sendable` `WirePacket` 切回 `@MainActor`。
   - 中長期可將控制封包替換為緊湊二進位格式（如 CBOR / Protobuf），進一步消除 `discoveryToken` 的 Base64 開銷。

---

## 4. 人數擴充上限（8 人）與 Full-Mesh 崩潰

### 4.1 目前「發現即連線」的瓶頸

檢視 `PeerTransport.swift` 可見明顯的人潮擴充瓶頸：
- **硬上限 8 人**：`maxConnectedPeers = 8`（L7）符合 Apple `MCSession` 的實務上限。
- **發現即連線（Eager Full-Mesh）**：
  - 在 `browser(_:foundPeer:withDiscoveryInfo:)`（L217–L250）中，只要 `localPeerID < remoteID` 且目前連線數 `< 8`，程式會**立刻**呼叫 `browser.invitePeer(...)`（L247），完全沒有距離、方向或使用者意圖判斷。
  - 在 `advertiser(_:didReceiveInvitationFromPeer:...)`（L184–L206）中，只要未達 8 人上限即無條件回傳 `invitationHandler(true, session)`（L203）。
- **連線狀態與資源放大**：
  - `PeerTransport.swift`（L17）為**每個 peer 建立獨立 `MCSession`**，而 `UWBRangingService.swift`（L19）又為**每個 peer 建立獨立 `NISession`**。N 人在場時形成雙重 Full-Mesh 管理負擔，總連線協商與 Bonjour 封包風暴呈 $O(N^2)$ 成長。
  - 在 30+ 人的展會／派對情境中，先走進 30 公尺 Wi-Fi/Bonjour 範圍的 8 位路人會直接佔滿所有連線槽位，導致**就站在使用者眼前 1.5 公尺的目標完全無法被邀請、無法取得 UWB 方向、甚至無法出現在雷達上**。
- **重試與輪詢開銷**：
  - `maxConnectionAttempts = 5` 與 `retryCooldown = 5.0`（`PeerTransport.swift` L8–L9）在密集環境下會反覆消耗射頻通道；且一旦某節點失敗達 5 次，`attemptCounts` 未提供跨時段衰減（只有成功連線或接受邀請才 `resetAttempts`）。
  - `VectorChatCoordinator.swift` L313 每 `150ms` 執行 `refreshTargeting()` 與 `cleanupStaleDisconnectedPeers()`，且 `handleSpatialUpdate`（L536）每次收到 UWB 更新又額外觸發一次 `refreshTargeting()`。

### 4.2 可落地解法：BLE RSSI Top-K → 按需連線（Lazy Connect）→ LRU 淘汰

```mermaid
flowchart TD
    A["環境中 30+ 位使用者<br/>(BLE 廣播匿名短 ID + Profile 摘要)"] --> B["BLE 掃描與滑動視窗 RSSI 平滑"]
    B --> C{"是否進入 Top-K<br/>(例：K = 6～8，RSSI 最強)?"}
    C -- 否 --> D["僅保留於『附近探索清單』<br/>不建立 MCSession / NISession"]
    C -- 是 --> E{"目前 Active Slots < 6?"}
    E -- 是 --> F["建立 MCSession + NISession<br/>(取得精準距離與方向)"]
    E -- 否 --> G{"使用者主動指向/點擊<br/>或新候選 RSSI 顯著勝出?"}
    G -- 是 --> H["LRU / 最低權重淘汰策略<br/>斷開最遠且無未讀/無活躍對話之舊連線"]
    H --> F
    G -- 否 --> D
```

具體策略設計：
1. **探索與連線解耦**：以 CoreBluetooth 廣告承載輕量匿名 ID 與暱稱／頭像摘要，取代 `MCNearbyServiceBrowser`「發現即連線」；`MCSession` 與 `NISession` 改為**按需升級（Lazy Connect）**。
2. **保留安全餘裕（Active Slots = 5～6）**：不要貼齊 8 人硬上限，預留 2 個彈性槽位給「使用者手動點擊附近清單」或「對方主動敲門」，確保即時互動不會被背景槽位卡死。
3. **淘汰優先序（Eviction Score）**：需要騰出槽位時，依序保護下列連線，其餘按分數淘汰：
   - **鎖定保護**：目前開啟聊天室的對象（`activeChatPeerID`）、目前指向鎖定的對象（`targeting.lockedPeerID`）、以及剛發過訊息未超過 2 分鐘的對話。
   - **淘汰候選**：優先斷開距離最遠（或 `uwbSuspended` / `direction == nil` 最久）、無未讀訊息、且 LRU 時間最早的連線。
4. **重試退避修正**：將 `maxConnectionAttempts` 改為指數退避（`5s → 15s → 45s`），並於一定冷卻時間（如 60s）後允許重新探測，避免暫時遮擋後永遠無法再連上。

---

## 5. 耗電、熱節流與 UWB 物理遮擋（NLOS）

### 5.1 多重感測器疊加的功耗與發熱分析

在 AR 模式下同時有多組高功耗管線併行，且目前**完全缺乏 `ProcessInfo.thermalState` 與 `isLowPowerModeEnabled` 的降頻感知**：

| 子系統 | 程式位置 | 目前行為／負載特徵 |
| :--- | :--- | :--- |
| **多 `NISession`（含 Camera Assistance）** | `UWBRangingService.swift`（L19、L87–L96） | 每個連線節點各建一個 `NISession`，且支援機型一律開啟 `config.isCameraAssistanceEnabled = true`，隨人數線性放大 UWB 射頻與融合計算耗電 |
| **多 `MCSession`（加密 P2P）** | `PeerTransport.swift`（L17、L134） | 每個節點獨立加密通道（`.required`），維持 AWDL / Wi-Fi Direct 長連線 |
| **`ARSession`（世界追蹤 + 相機）** | `ARCameraHUDView.swift`（L319–L330、L349–L385） | 啟動 `ARWorldTrackingConfiguration`，每 `1/30s`（30fps）執行 `simd_inverse`、逐節點座標投影並派發 `Task { @MainActor }` 更新 SwiftUI `@State projectedPoints` |
| **`CoreMotion`（20Hz）** | `DeviceMotionService.swift`（L10–L33） | 以 `.userInteractive` QoS 持續 20Hz 取樣重力向量並每秒 20 次派發回 `@MainActor`，即使在「純文字聊天室」開啟期間亦未暫停 |
| **維護迴圈 + 即時觸發** | `VectorChatCoordinator.swift`（L311–L321、L536） | 每 `150ms` 執行一次 `refreshTargeting()`，加上每次 `handleSpatialUpdate` 又立即呼叫一次，8 人同時更新時 UI 重繪與狀態 diff 頻率過高 |

在夏季戶外或展會邊充電邊使用時，上述疊加極易觸發 iOS **熱節流（`.serious` / `.critical`）**，導致螢幕自動降亮度、UWB 測距變慢甚至 AR 掉幀卡死。

### 5.2 UWB 物理遮擋（NLOS）與 `direction == nil` UX 失明問題

當手機放入口袋、目標背對使用者、或中間隔著人體／金屬柱時，UWB 晶片常**仍能取得 `distance`，但 `object.direction` 會變為 `nil`**。目前程式碼在此情況下有兩處明顯的 UX 缺陷：

1. **畫面直接「蒸發」或無法鎖定**
   - `TargetingEngine.swift` L76（`.horizontal`）與 L85（`.cameraAxis`）直接執行 `guard let direction = spatial.direction else { return nil }`，沒有方向的節點會立刻失去候選資格。
   - `DirectionalScannerView.swift` L103–L105 要求 `dir` 與 `dist` 皆非 `nil` 才繪製雷達點；`ARCameraHUDView.swift` L362–L380 在 `worldPosition == nil` 且 `direction == nil` 時也不會顯示標籤。使用者會誤以為「對方突然走掉了」或「App 壞掉了」。
2. **舊方向凍結（缺乏獨立新鮮度）**
   - 在 `VectorChatCoordinator.swift` L505–L511 中，當新進樣本的 `direction == nil` 時，程式使用 `?? peer.spatial?.rawDirection` **靜默沿用舊方向**，且 `updatedAt` 仍會被更新為當前時間 `Date()`（L530）。這導致目標明明已經被遮擋、無法定位方向，雷達卻假裝箭頭依然精準有效，直到斷線為止。

### 5.3 可落地 UX 降級與節能架構

1. **拆開 `distanceUpdatedAt` 與 `directionUpdatedAt`**
   - 在 `SpatialReading` 新增獨立的 `directionUpdatedAt: Date?`（與可選的 `directionConfidence`）。若方向超過 1.5s 未更新，即使距離仍在持續更新，也要明確進入**「僅有距離（Distance-Only）」降級模式**，絕不拿陳舊方向誤導使用者。
2. **NLOS 距離光環（Distance-Only Ring / Halo）UI**
   - 當 `distance != nil && direction == nil` 時，在 `DirectionalScannerView` 畫出**與該距離等半徑的虛線發光環**（附帶小型標籤「`2.4m · 方向受遮擋`」），並於 `ARCameraHUDView` 邊緣顯示非方向性提示條；使用者仍可點擊進入聊天或參考既有 `NearbyPeerDrawer`，而不是面對一片空白。
3. **動態降頻（Dynamic Throttling）策略表**

| 系統狀態／場景 | `ARSession` | `DeviceMotionService` | UWB / `refreshTargeting` | 說明 |
| :--- | :--- | :--- | :--- | :--- |
| 正常前景 · `AR` 模式 | 30fps（`projectedPoints` 差異才更新） | 可降為 0Hz（改由 ARFrame 取得姿態） | 全速（上限 10–15Hz 節流 UI） | 避免 AR 與 CoreMotion 重複取樣 |
| 正常前景 · `SCAN` 模式 | 暫停並解除 attach | 15–20Hz | 節流至 10Hz | 節省最耗電的相機管線 |
| 開啟聊天室 Sheet | 暫停或降為低解析 | 暫停（0Hz） | 維持目前聊天對象的連線即可 | 聊天打字時不需要高頻空間掃描 |
| 偵測到口袋／朝下靜置（>5s） | **自動切回 `SCAN` 省電** | 降為 2Hz | 暫停非必要測距 | 用重力向量判斷是否已放下手機 |
| `thermalState == .serious` / 低電量模式 | 強制提醒並可降級回 `SCAN` | 10Hz | 僅維持鎖定／最近 Top-3 節點 | 防止機身過熱降頻當機 |
| `thermalState == .critical` | 立即強制關閉 AR | 暫停 | 僅保留文字 P2P 通道 | 確保通訊功能不中斷 |

4. **集中節流 UI 狀態寫入**
   - 移除 `VectorChatCoordinator.swift` L536 在每個 `handleSpatialUpdate` 內立即呼叫 `refreshTargeting()` 的行為，統一交由固定頻率排程（例：100–150ms）合併批次更新，減少 SwiftUI 視圖樹 diff 次數。

---

## 6. 本地儲存、跨平台互通與離開 10m 續聊限制

### 6.1 本地儲存：`UserDefaults` 全量 JSON 序列化的問題

檢視 `LocalStore.swift` 與 `VectorChatCoordinator.swift`：
- `LocalStore.swift`（L62–L78）將**所有使用者的聊天紀錄**（每位最多 `maxMessagesPerPeer = 200` 則，L4）塞進單一 `UserDefaults` key（`vectorchat.v2.chatHistories`）。
- 每次發送訊息或收到 `.chatAck` 標記已讀時，`VectorChatCoordinator.swift`（L594–L612）都會呼叫 `store.saveChatHistories(chatMessages)`，對**整包字典**執行截斷、`JSONEncoder` 編碼並寫回 `UserDefaults`。
- `LocalStore.clearHistory(for:)`（L80–L84）甚至先 `loadChatHistories()` 全量反序列化，刪掉單一 key 後再全量寫回。

**風險**：`UserDefaults` 本質是全量載入記憶體的 plist 偏好設定，不具查詢索引或局部寫入能力。當累積 50 位聯絡人（最多 10,000 則訊息）或未來加入圖片縮圖／檔案 metadata 後，單次收發訊息的 I/O 寫入放大與 App 啟動解析延遲會急速惡化，且跨版本 schema 遷移困難。

**演進路徑**：
- 改用 **SQLite（建議 GRDB）或 SwiftData**，建立 `peers`、`messages`（索引 `(peer_id, timestamp DESC)`）、`attachments` 三張表，實現單筆 insert / update（`delivery_state`）與聊天室分頁載入（每頁 30 則）。
- 圖片／語音／檔案本體存放於 `Application Support/Media/<attachmentID>` 獨立目錄（設定 `isExcludedFromBackup` 避免塞爆 iCloud 備份），資料庫僅儲存相對路徑與快取縮圖狀態。
- `UserDefaults` 僅保留 `localPeerID`、`isStealth` 與輕量 UI 偏好設定。

### 6.2 跨平台互通（Android FiRa UWB）

目前架構完全鎖死在 Apple 生態系：
- **探索與傳輸**：`PeerTransport.swift` 依賴 Apple 專有 `MultipeerConnectivity`（基於 AWDL，Android 無法連線）。
- **UWB 交握格式**：`UWBRangingService.swift`（L66–L79）透過 `NSKeyedArchiver` / `NSKeyedUnarchiver` 序列化 `NIDiscoveryToken`（Apple 專有二進位格式，Android UWB Jetpack 無法解碼）。

**演進路徑（面向未來跨平台）**：
1. 抽象出 `PeerTransportProtocol` 與 `RangingSessionProtocol`（注意：**現階段勿過度包裝，待實際啟動 Android 互通時再抽出**）。
2. 控制與探索面改用跨平台 **BLE GATT OOB（Out-of-Band）**：依 FiRa / CCC 規範交換標準化 `UWBConfig`（Session ID、Channel、Preamble Index、STS/Address）。
3. 資料面視場景採用 **Wi-Fi Direct / 區域網路（mDNS + TCP/QUIC）** 或 BLE L2CAP CoC（低頻寬文字訊息），讓 iOS（`NearbyInteraction`）與 Android（`androidx.core.uwb`）能在同一個空間內互通測距與聊天。

### 6.3 離開 10m 續聊限制

目前產品是純離線短距架構：
- `TargetingEngine.swift`（L14）與 `DirectionalScannerView.swift`（L6）將有效互動範圍設定在 `8.0m`。
- 離開 P2P 有效距離（通常室內 8–15m）後，`MCSession` 斷線，`cleanupStaleDisconnectedPeers()`（`VectorChatCoordinator.swift` L584–L592）於 **30 秒後將該節點從 `peers` 移除**。
- 現實 UX 痛點：使用者在咖啡廳或展會現場鎖定對方、聊得很愉快，一轉身離開去拿飲料或各自搭車回家，對話即徹底失聯。

**演進路徑（維持隱私核心價值的漸進方案）**：
- **預設保持零帳號、純離線、匿名的近場模式**（不破壞產品核心賣點與隱身承諾）。
- **近場相遇建立信任金鑰（TOFU / Mutual Opt-In）**：當雙方在 8m 內對話並明確點擊「保留對話／加為聯絡人」時，透過 P2P 交換彼此的長期公鑰（`Curve25519`）與隨機 Mailbox ID，簽署雙向信任關係。
- **選擇性 E2EE 雲端中繼**：僅針對已互信的對話，在偵測到 P2P 斷線後自動 fallback 至無知識（Zero-Knowledge）雲端中繼（如 CloudKit / 輕量 WebSocket Relay + APNs 推播），伺服器僅見加密密文，無法讀取內容或取得現場位置資訊。
- **本地歷史保留**：將 `cleanupStaleDisconnectedPeers` 改為「移除雷達即時空間物件，但保留有歷史訊息的聯絡人於聊天清單」，避免已聊過天的對象 30 秒後消失無蹤。

---

## 7. Top 5 高 ROI 技術改善優先序

依 **「UX 影響力 × 實作成本比」** 排序，建議分三階段推進：

| 優先序 | 改善項目 | UX 影響力 | 實作成本 | 預計修改目標檔案 | 核心價值 |
| :---: | :--- | :---: | :---: | :--- | :--- |
| **1** | **NLOS 距離光環（`direction == nil` 降級）＋ 獨立 `directionUpdatedAt` ＋ `scenePhase` 資源管理** | 高 | **極低**（1–2 天） | `NearbyPeer.swift`、`VectorChatCoordinator.swift`、`TargetingEngine.swift`、`DirectionalScannerView.swift`、`ARCameraHUDView.swift`、`RootHUDView.swift` | 立刻解決「手機放口袋／遮擋雷達消失或方向凍結」的誤導體驗，同時在切背景／開聊天室時大幅省電降溫 |
| **2** | **動態降頻與熱節流保護（`thermalState` 感知 + AR 模式關閉重複 `CoreMotion` + 合併 `refreshTargeting`）** | 高 | **低**（1–2 天） | `VectorChatCoordinator.swift`、`DeviceMotionService.swift`、`ARCameraHUDView.swift` | 顯著改善實機連續掃描 10 分鐘以上的發熱與掉電，避免展會現場熱節流卡死 |
| **3** | **BLE 背景探索＋本地通知喚醒 → 前景升級 UWB / MC（含通知 Deep Link）** | **極高** | 中（4–7 天） | 新增 `BLEBackgroundDiscoveryService.swift`、`Info.plist`、`NotificationService.swift`、`VectorChatCoordinator.swift` | 根本解決本架構最嚴重的「鎖屏／進背景即失聯」P0 痛點，讓產品從 Demo 躍升為日常可用通訊工具 |
| **4** | **BLE RSSI Top-K 過濾＋Lazy Connect（按需升級）＋ LRU／距離淘汰策略** | 高（人潮場景關鍵） | 中（4–6 天） | `PeerTransport.swift`、`UWBRangingService.swift`、`VectorChatCoordinator.swift` | 突破 8 人 Full-Mesh 牆，確保在 30+ 人展會或派對中永遠連得上「眼前最近」且「使用者主動選中」的人 |
| **5** | **SQLite / SwiftData 儲存遷移 ＋ `MCSession.sendResource` / `startStream` 雙通道分離** | 中高（支援多媒體必備） | 中高（5–8 天） | `LocalStore.swift`、`PeerTransport.swift`、`WirePacket.swift`、`ChatMessage.swift` | 消除 `UserDefaults` 全量寫入放大，並於導入圖片／語音前先避開 Base64 膨脹與 Head-of-Line Blocking |

> **註**：跨平台 Android FiRa UWB 與選擇性 E2EE 雲端中繼雖具長期策略價值，但牽涉跨端協定設計與後端維運成本，建議在完成上述 Top 5、驗證 iOS 單端高留存場景後，再納入下一階段里程碑評估。
