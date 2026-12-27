# Vector Chat Documentation

## 📚 Main Documentation

- [Product Vision & v2 Spec (`goal.md`)](goal.md) — 2077-inspired directional communication goals, MVP spec, wire protocol, and roadmap
- [Runtime Workflow, Testing & Build Guide (`workflow.md`)](workflow.md) — end-to-end flow diagrams, free Apple Account device testing, `xcodebuild` commands, and Git branching convention
- [Product Strategy & Commercial Viability (`strategy.md`)](strategy.md) — positioning, B2B/community/anchor scenarios, P0–P2 improvements, and GTM validation metrics
- [Architecture Bottlenecks & UX Analysis (`bottlenecks.md`)](bottlenecks.md) — code-grounded analysis of background limits, payload scaling, 8-peer cap, power/NLOS, and top 5 mitigations
- [Project README (English)](../README.md)
- [Project README (繁體中文)](translations/README_ZH-TW.md)
- [Translation Index](translations/README.md)

## 🏗️ v2 Architecture Overview

Vector Chat v2 uses a clean separation between pure spatial/targeting logic, offline P2P services, and SwiftUI HUD views:

- **App**: `VectorChatApp.swift` — sole `@main` entry point.
- **Models**: `UserProfile.swift`, `ChatMessage.swift`, `WirePacket.swift`, `NearbyPeer.swift`.
- **Core**: `AppLog.swift`, `SpatialMath.swift`, `TargetingEngine.swift`, `LocalStore.swift`.
- **Services**:
  - `PeerTransport.swift` — `@MainActor` multi-`MCSession` encrypted P2P transport with deterministic UUID invitation ordering.
  - `UWBRangingService.swift` — `@MainActor` multi-`NISession` ranging service supporting suspension recovery and shared `ARSession` Camera Assistance.
  - `SimulationService.swift` — virtual nearby peers, heading rotation, and auto-reply chat for Simulator testing.
  - `NotificationService.swift` — local notification wrapper.
  - `VectorChatCoordinator.swift` — single `@Observable @MainActor` state coordinator.
- **Views**: `RootHUDView.swift`, `Scanner/` (`DirectionalScannerView`, `ARCameraHUDView`), `Chat/` (`ChatRoomView`, `ProfileEditorView`), and `Components/` (`HUDTheme`, `TargetProfileCard`, `NearbyPeerDrawer`).

## 🔧 Key Technical Decisions

- **Coordinate System**: Strictly follows Apple's `NINearbyObject.direction` (`+x` right, `+y` up, `-z` straight ahead). Azimuth = `atan2(x, -z)`.
- **Pointing Lock**: `18°` acquire / `26°` release hysteresis, `0.22s` lock ramp, `0.25s` switch dwell, `8.0m` max range.
- **Privacy**: Stealth mode operates at the protocol layer (stops broadcasting `UserProfile` and emits `.stealthState(isStealth: true)`).
- **Testing**: Pure core modules (`SpatialMath`, `TargetingEngine`, `WirePacket`, `LocalStore`) are unit-tested with Swift Testing in `vector-chatTests/vector_chatTests.swift`.
