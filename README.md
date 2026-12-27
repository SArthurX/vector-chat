# Vector Chat — Directional UWB Communication (v2)

A Cyberpunk-inspired, offline-first iOS MVP that lets you **point at someone nearby to scan their public profile and start a direct 1-on-1 chat** using Apple Ultra Wideband (`NearbyInteraction`), optional `ARKit` Camera Assistance, and encrypted peer-to-peer networking (`MultipeerConnectivity`).

## 🌐 Documentation

- 🇺🇸 [English](README.md) (Current)
- 🇹🇼 [繁體中文](docs/translations/README_ZH-TW.md)
- 🎯 [Product Vision & v2 Spec (`docs/goal.md`)](docs/goal.md)
- 📚 [Documentation Index (`docs/README.md`)](docs/README.md)

## ✨ Key Features

- **Dual-Mode Cyberpunk HUD**
  - **Directional Scanner (Default)**: Battery-friendly compass strip, 2m/4m/6m/8m radar rings, `±18°` lock cone, progress reticle, and haptic feedback on lock.
  - **AR Optic HUD (One-Tap Toggle)**: Real-time `ARSCNView` + `NISession.setARSession(_:)` Camera Assistance with floating target badges projected in screen space (automatically falls back to a virtual perspective grid in the iOS Simulator).
- **Accurate Spatial Math & Hysteresis Targeting**
  - Properly follows Apple's `NINearbyObject.direction` coordinate system (`+x` right, `+y` up, `-z` straight ahead).
  - Exponential smoothing for distance and direction, plus `18°` acquire / `26°` release hysteresis and dwell-based target switching.
- **Public Profile & Protocol-Level Stealth**
  - Customize your nickname, title, status, up to 3 tags, bio, avatar symbol, and neon accent color.
  - Toggle **Stealth Mode** to stop broadcasting your profile at the protocol layer — nearby devices only see an encrypted signal and cannot initiate new chats.
- **Offline 1-on-1 Directional Chat**
  - Zero server, zero account required — encrypted `MCSession` per peer carrying `WirePacket` JSON payloads.
  - Delivery acknowledgments (`sending` / `delivered` / `failed`), unread badges, in-app HUD banners, local notifications, and local persistence (up to 200 messages per peer).
- **Built-in Simulation Mode**
  - Automatically activates on devices without UWB hardware (including the iOS Simulator) with 3 virtual nearby nodes (`V`, `Judy`, and stealth node `Kira`), a virtual heading slider, and auto-reply chat.

## 📱 Requirements

- **Xcode**: 16.0 or newer
- **iOS**: 17.0 or newer
- **Hardware**: iPhone 11 or newer (U1 / U2 chip) for real UWB ranging; Simulator supported via Simulation Mode

## 🏗️ Architecture

```
vector-chat/
├── App/
│   └── VectorChatApp.swift              # App entry point (dark color scheme)
├── Models/
│   ├── UserProfile.swift                # Public profile card & presets
│   ├── ChatMessage.swift                # Message & delivery state
│   ├── WirePacket.swift                 # Codable P2P packet protocol
│   └── NearbyPeer.swift                 # Peer state & spatial readings
├── Core/
│   ├── AppLog.swift                     # os.Logger channels
│   ├── SpatialMath.swift                # UWB math, smoothing, radar & AR projection
│   ├── TargetingEngine.swift            # Pure state-machine lock & hysteresis engine
│   └── LocalStore.swift                 # UserDefaults JSON persistence
├── Services/
│   ├── PeerTransport.swift              # Multi-MCSession encrypted P2P transport
│   ├── UWBRangingService.swift          # Multi-NISession ranging & ARSession fusion
│   ├── SimulationService.swift          # Virtual targets & auto-reply chat
│   ├── NotificationService.swift        # Local notification wrapper
│   └── VectorChatCoordinator.swift      # Single source of truth (@Observable @MainActor)
└── Views/
    ├── RootHUDView.swift                # Main container, top bar & incoming banner
    ├── Scanner/
    │   ├── DirectionalScannerView.swift # Default compass + radar scanner HUD
    │   └── ARCameraHUDView.swift        # AR optic HUD & simulator backdrop
    ├── Chat/
    │   ├── ChatRoomView.swift           # 1-on-1 directional chat UI
    │   └── ProfileEditorView.swift      # Profile & stealth editor
    └── Components/
        ├── HUDTheme.swift               # Cyberpunk palette & shared HUD shapes
        ├── TargetProfileCard.swift      # Scanned target profile / stealth card
        └── NearbyPeerDrawer.swift       # Expandable nearby nodes drawer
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
2. Select your signing team for physical device testing, or run directly on the iOS Simulator (Simulation Mode activates automatically).
3. Grant **Local Network**, **Nearby Interaction**, **Camera** (optional for AR mode), and **Notifications** permissions when prompted.

## 🧪 Unit Tests

Tests live in `vector-chatTests/vector_chatTests.swift` (Swift Testing) covering `SpatialMath`, `TargetingEngine` (ramp, hysteresis, dwell switching, range limits), `WirePacket` round-trip encoding, and `LocalStore` persistence & truncation.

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

## 📄 License

MIT License — see [LICENSE](LICENSE).
