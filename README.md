# Vector Chat — Directional UWB Communication

A Cyberpunk-inspired, offline-first iOS MVP that lets you **point at someone nearby to scan their public profile and start a direct 1-on-1 chat** using Apple Ultra Wideband (`NearbyInteraction`), `CoreMotion` gravity leveling, optional `ARKit` Camera Assistance, and encrypted peer-to-peer networking (`MultipeerConnectivity`).

**Languages**: 🇺🇸 [English](README.md) · 🇹🇼 [繁體中文](docs/translations/README_ZH-TW.md) · 🇯🇵 [日本語](docs/translations/README_JA.md) · 🇫🇷 [Français](docs/translations/README_FR.md) · 🇪🇸 [Español](docs/translations/README_ES.md)

## 📚 Documentation

- 🎯 [Product Vision & Technical Spec (`docs/goal.md`)](docs/goal.md) — design goals, MVP spec, wire protocol, and roadmap
- 🧭 [Runtime Workflow, Testing & CI Guide (`docs/workflow.md`)](docs/workflow.md) — sequence/flow diagrams, free Apple Account device testing, CI sideloading, and Git branching conventions
- 💼 [Product Strategy & Commercial Viability (`docs/strategy.md`)](docs/strategy.md) — positioning, B2B/community/anchor scenarios, P0–P2 improvements, and validation metrics
- 🧱 [Architecture Bottlenecks & UX Analysis (`docs/bottlenecks.md`)](docs/bottlenecks.md) — background limits, payload scaling, 8-peer cap, power/NLOS, and mitigation priorities

## ✨ Key Features

- **Dual-Mode Cyberpunk HUD**
  - **Directional Scanner (Default)**: Battery-friendly compass strip, 2m/4m/6m/8m radar rings, `±18°` lock cone, posture telemetry badge, progress reticle, and haptic feedback on lock.
  - **AR Optic HUD (One-Tap Toggle)**: Real-time `ARSCNView` + `NISession.setARSession(_:)` Camera Assistance with floating target badges projected in screen space (automatically falls back to a virtual perspective grid in the iOS Simulator).
- **Gravity-Aligned Tilt Compensation & Mode-Aware Locking**
  - `DeviceMotionService` streams gravity at 20 Hz (`CoreMotion`) and projects raw UWB vectors into a leveled horizontal frame (`SpatialMath.levelDirection`), eliminating azimuth distortion when holding the phone at a natural 35°–45° tilt.
  - **SCAN Mode (`.horizontal`)** locks by leveled horizontal azimuth and world elevation; **AR Mode (`.cameraAxis`)** locks by 3D off-axis angle relative to the physical rear camera axis.
  - Exponential smoothing (`alpha = 0.35`) with `18°` acquire / `26°` release hysteresis and `0.25s` switch dwell prevents jitter.
- **AR Spatial Convergence Guidance**
  - Listens to `NIAlgorithmConvergence` (`session(_:didUpdateAlgorithmConvergence:for:)`) and surfaces localized calibration hints (insufficient lighting, horizontal/vertical sweep, movement) in the AR HUD.
- **Public Profile & Protocol-Level Stealth**
  - Customize your nickname, title, status, up to 3 tags, bio, avatar symbol, and neon accent color.
  - Toggle **Stealth Mode** to stop broadcasting your profile at the protocol layer — nearby devices only see an encrypted signal and cannot initiate new chats.
- **Offline 1-on-1 Directional Chat**
  - Zero server, zero account required — encrypted `MCSession` per peer carrying `WirePacket` JSON payloads.
  - Delivery acknowledgments (`sending` / `delivered` / `failed`), unread badges, in-app HUD banners, local notifications, and local persistence (up to 200 messages per peer).
- **Built-in Simulation Mode (With Real 3D Tilt)**
  - Automatically activates on devices without UWB hardware (including the iOS Simulator) with 3 virtual nearby nodes (`V`, `Judy`, and stealth node `Kira`), horizontal heading (`-90°` to `+90°`) and pitch (`0°` to `75°`) sliders feeding the exact same leveling pipeline, a compensation ON/OFF toggle, AR calibration simulation, and auto-reply chat.

## 📱 Requirements

- **Xcode**: 16.0 or newer
- **iOS**: 17.0 or newer
- **Hardware**: iPhone 11 or newer (U1 / U2 chip) for real UWB ranging; Simulator supported via Simulation Mode
- **Apple Account**: A **free** Apple Account (Personal Team) is sufficient for real-device testing — no paid Developer Program capability is required (`vector-chat.entitlements` is empty)

## 🏗️ Architecture

```text
.
├── .github/workflows/
│   └── ios-ci.yml                       # Automated tests & unsigned IPA packaging
├── docs/
│   ├── goal.md                          # Product vision & technical spec
│   ├── workflow.md                      # Runtime flows, testing, CI & Git conventions
│   ├── strategy.md                      # Positioning & commercial viability
│   ├── bottlenecks.md                   # Architecture & UX bottleneck analysis
│   └── translations/                    # Localized READMEs (source of truth: ZH-TW)
│       ├── README_ZH-TW.md              # Traditional Chinese (primary source)
│       ├── README_JA.md                 # Japanese
│       ├── README_FR.md                 # French
│       └── README_ES.md                 # Spanish
├── vector-chat/
│   ├── App/
│   │   └── VectorChatApp.swift          # Sole @main entry point (dark color scheme)
│   ├── Models/
│   │   ├── UserProfile.swift            # Public profile card & presets
│   │   ├── ChatMessage.swift            # Message & delivery state
│   │   ├── WirePacket.swift             # Codable P2P packet protocol
│   │   └── NearbyPeer.swift             # Peer state, spatial readings & convergence
│   ├── Core/
│   │   ├── AppLog.swift                 # os.Logger channels
│   │   ├── SpatialMath.swift            # UWB math, tilt leveling, smoothing & projection
│   │   ├── TargetingEngine.swift        # Mode-aware lock & hysteresis state machine
│   │   └── LocalStore.swift             # UserDefaults JSON persistence
│   ├── Services/
│   │   ├── PeerTransport.swift          # Multi-MCSession encrypted P2P transport
│   │   ├── UWBRangingService.swift      # Multi-NISession ranging, convergence & AR fusion
│   │   ├── DeviceMotionService.swift    # CoreMotion gravity stream (20 Hz)
│   │   ├── SimulationService.swift      # Virtual targets, tilt sim & auto-reply chat
│   │   ├── NotificationService.swift    # Local notification wrapper
│   │   └── VectorChatCoordinator.swift  # Single source of truth (@Observable @MainActor)
│   └── Views/
│       ├── RootHUDView.swift            # Main container, top bar & incoming banner
│       ├── Scanner/
│       │   ├── DirectionalScannerView.swift # Default compass + radar scanner HUD
│       │   └── ARCameraHUDView.swift    # AR optic HUD & simulator backdrop
│       ├── Chat/
│       │   ├── ChatRoomView.swift       # 1-on-1 directional chat UI
│       │   └── ProfileEditorView.swift  # Profile & stealth editor
│       └── Components/
│           ├── HUDTheme.swift           # Cyberpunk palette & shared HUD shapes
│           ├── TargetProfileCard.swift  # Scanned target profile / stealth card
│           └── NearbyPeerDrawer.swift   # Expandable nearby nodes drawer
└── vector-chatTests/
    └── vector_chatTests.swift           # Swift Testing unit test suite
```

### Wire Protocol

```swift
enum WirePacket: Codable, Equatable, Sendable {
    case discoveryToken(Data)          // Archived NIDiscoveryToken
    case profile(UserProfile)          // Public profile broadcast/update
    case stealthState(isStealth: Bool) // Protocol-level stealth flag
    case chatMessage(ChatMessage)      // 1-on-1 text message
    case chatAck(messageID: UUID)      // Delivery acknowledgment
}
```

## 🚀 Quick Start

1. Open `vector-chat.xcodeproj` in Xcode 16+.
2. **Simulator**: Select `iPhone 16` (or any iOS 17+/18+ Simulator) and press `Cmd + R` — Simulation Mode activates automatically.
3. **Physical Device (Free Apple Account)**: Set **Team** to your **Personal Team** (adjust Bundle ID if needed), enable **Developer Mode** on iPhone, install with `Cmd + R`, and trust the certificate in **Settings > General > VPN & Device Management**.
4. Grant **Local Network**, **Nearby Interaction**, **Camera** (optional for AR mode), and **Notifications** permissions when prompted.

## 🤖 CI/CD & Unsigned IPA

The workflow in [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) works without a paid Apple Developer account:

- **`build-and-test`** (automatic on push to `main`, `feat/**`, `fix/**`, tags `v*`, and PRs to `main`): runs `xcodebuild test -only-testing:vector-chatTests` on an available iPhone Simulator.
- **`package-unsigned-ipa`** (manual `workflow_dispatch` or tags `v*`): builds a Release `iphoneos` binary with `CODE_SIGNING_ALLOWED=NO` and uploads `vector-chat-unsigned.ipa` as an artifact (30-day retention). Testers can sideload it using **Sideloadly**, **AltStore**, or **SideStore** with a free Apple Account (7-day re-sign limit).

## 🧪 Unit Tests

Tests live in `vector-chatTests/vector_chatTests.swift` (Swift Testing — 14 test cases on `main`) covering `SpatialMath` (angles, radar clamping, FOV projection, tilt/roll leveling round-trip, gravity pitch), `TargetingEngine` (lock ramp, hysteresis, dwell switching, range limits, `.horizontal` vs `.cameraAxis`), `WirePacket` round-trip encoding, and `LocalStore` persistence & truncation.

```bash
xcodebuild test \
  -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:vector-chatTests
```

## ⚠️ Known Platform Constraints

- iOS suspends `NISession` when the app enters the background; both peers need to keep the app in the foreground for live UWB ranging.
- Effective UWB lock range is configured to 8 m (optimal indoors under 10 m without heavy metal obstructions).
- `MultipeerConnectivity` supports up to 8 simultaneous peer sessions.
- See [`docs/bottlenecks.md`](docs/bottlenecks.md) for detailed mitigation strategies.

## 📄 License

GNU General Public License v3.0 (GPL-3.0) — see [LICENSE](LICENSE).
