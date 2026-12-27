# Vector Chat — Comunicación direccional por UWB

> Este documento es la traducción al español de la [versión en chino tradicional (`README_ZH-TW.md`)](README_ZH-TW.md), que sirve como fuente principal de mantenimiento.

Un MVP para iOS sin conexión inspirado en *Cyberpunk 2077* («mirar para conectar»): combina Ultra Wideband de Apple (`NearbyInteraction`), nivelación por gravedad (`CoreMotion`), asistencia de cámara `ARKit` opcional y red punto a punto cifrada (`MultipeerConnectivity`) para que baste con **apuntar tu iPhone hacia alguien cercano, escanear su perfil público e iniciar un chat 1 a 1**.

**Idiomas**: 🇺🇸 [English](../../README.md) · 🇹🇼 [繁體中文](README_ZH-TW.md) · 🇯🇵 [日本語](README_JA.md) · 🇫🇷 [Français](README_FR.md) · 🇪🇸 [Español](README_ES.md)

## 📚 Documentación

- 🎯 [Visión de producto y especificación técnica (`docs/goal.md`)](../goal.md) — objetivos, especificación MVP, protocolo y hoja de ruta
- 🧭 [Flujo de ejecución, pruebas y CI (`docs/workflow.md`)](../workflow.md) — diagramas, pruebas con cuenta Apple gratuita, CI/sideload y convenciones de Git
- 💼 [Estrategia de producto y viabilidad comercial (`docs/strategy.md`)](../strategy.md) — posicionamiento, escenarios B2B/comunidad/anclas, mejoras y métricas
- 🧱 [Cuellos de botella y análisis de UX (`docs/bottlenecks.md`)](../bottlenecks.md) — límites en segundo plano, paquetes grandes, tope de 8 nodos, energía/NLOS y prioridades

## ✨ Características principales

- **HUD Cyberpunk de doble modo**
  - **Escáner direccional (predeterminado)**: modo de bajo consumo con brújula horizontal, anillos de radar de 2m/4m/6m/8m, cono de bloqueo de `±18°`, indicador de inclinación, retícula de progreso y respuesta háptica al bloquear.
  - **HUD de cámara AR (cambio con un toque)**: integra `ARSCNView` y `NISession.setARSession(_:)` para proyectar insignias de perfil sobre la cámara real (en el Simulator cambia automáticamente a una cuadrícula virtual en perspectiva).
- **Compensación de inclinación por gravedad y bloqueo según modo**
  - `DeviceMotionService` lee la gravedad a 20 Hz (`CoreMotion`) y proyecta los vectores UWB sin procesar al plano horizontal (`SpatialMath.levelDirection`), eliminando la distorsión de acimut al sostener el teléfono inclinado (35°–45°).
  - El modo **SCAN (`.horizontal`)** bloquea según el acimut horizontal compensado y la elevación global; el modo **AR (`.cameraAxis`)** bloquea según el ángulo 3D respecto al eje físico de la cámara trasera.
  - Suavizado exponencial (`alpha = 0.35`), histéresis de `18°` adquisición / `26°` liberación y `0.25s` de espera antes de cambiar de objetivo.
- **Guía de convergencia espacial AR**
  - Escucha `NIAlgorithmConvergence` (`session(_:didUpdateAlgorithmConvergence:for:)`) y muestra avisos de calibración en el HUD AR (poca luz, barrido horizontal/vertical insuficiente, falta de movimiento).
- **Perfil público y modo sigilo a nivel de protocolo**
  - Personaliza apodo, cargo, estado, hasta 3 etiquetas, biografía, icono y color neón.
  - Activar el **modo sigilo** detiene el envío del perfil a nivel de protocolo: los dispositivos cercanos solo ven una señal cifrada anónima y no pueden iniciar nuevos chats.
- **Chat direccional 1 a 1 sin conexión**
  - Sin servidor ni cuentas: cada par mantiene su propia `MCSession` cifrada intercambiando paquetes JSON `WirePacket`.
  - Confirmaciones de entrega (`sending` / `delivered` / `failed`), contador de no leídos, banners HUD, notificaciones locales y persistencia local (hasta 200 mensajes por par).
- **Modo de simulación integrado (con inclinación 3D real)**
  - Se activa automáticamente sin hardware UWB (incluido iOS Simulator), con 3 nodos virtuales (`V`, `Judy` y el nodo sigiloso `Kira`), controles de rumbo (`-90°` a `+90°`) e inclinación (`0°` a `75°`) conectados al mismo pipeline de nivelación, interruptor de compensación ON/OFF, calibración AR simulada y respuestas automáticas.

## 📱 Requisitos

- **Xcode**: 16.0 o posterior
- **iOS**: 17.0 o posterior
- **Hardware**: iPhone 11 o superior (chip U1 / U2) para UWB real; compatible con Simulator mediante modo de simulación
- **Cuenta Apple**: basta una cuenta Apple **gratuita** (Personal Team) para probar en dispositivo real (`vector-chat.entitlements` está vacío y no requiere capacidades de pago)

## 🏗️ Arquitectura

```text
.
├── .github/workflows/
│   └── ios-ci.yml                       # Pruebas automáticas y empaquetado IPA sin firmar
├── docs/
│   ├── goal.md                          # Visión de producto y especificación técnica
│   ├── workflow.md                      # Flujos, pruebas, CI y convenciones de Git
│   ├── strategy.md                      # Estrategia y viabilidad comercial
│   ├── bottlenecks.md                   # Cuellos de botella y análisis de UX
│   └── translations/                    # README multilingüe (fuente: ZH-TW)
│       ├── README_ZH-TW.md              # Chino tradicional (fuente principal)
│       ├── README_JA.md                 # Japonés
│       ├── README_FR.md                 # Francés
│       └── README_ES.md                 # Español
├── vector-chat/
│   ├── App/
│   │   └── VectorChatApp.swift          # Punto de entrada @main (tema oscuro)
│   ├── Models/
│   │   ├── UserProfile.swift            # Perfil público y ajustes predefinidos
│   │   ├── ChatMessage.swift            # Mensaje y estado de entrega
│   │   ├── WirePacket.swift             # Protocolo JSON P2P
│   │   └── NearbyPeer.swift             # Estado del par, lecturas espaciales y convergencia
│   ├── Core/
│   │   ├── AppLog.swift                 # Canales de registro os.Logger
│   │   ├── SpatialMath.swift            # Cálculos UWB, nivelación, suavizado y proyección
│   │   ├── TargetingEngine.swift        # Máquina de estados de bloqueo e histéresis
│   │   └── LocalStore.swift             # Persistencia JSON en UserDefaults
│   ├── Services/
│   │   ├── PeerTransport.swift          # Transporte P2P multi-MCSession cifrado
│   │   ├── UWBRangingService.swift      # Medición multi-NISession, convergencia y AR
│   │   ├── DeviceMotionService.swift    # Gravedad CoreMotion (20 Hz)
│   │   ├── SimulationService.swift      # Objetivos virtuales, inclinación y auto-respuesta
│   │   ├── NotificationService.swift    # Notificaciones locales
│   │   └── VectorChatCoordinator.swift  # Fuente única de estado (@Observable @MainActor)
│   └── Views/
│       ├── RootHUDView.swift            # Contenedor principal, barra superior y banners
│       ├── Scanner/
│       │   ├── DirectionalScannerView.swift # HUD de radar direccional predeterminado
│       │   └── ARCameraHUDView.swift    # HUD de cámara AR y fondo virtual
│       ├── Chat/
│       │   ├── ChatRoomView.swift       # Interfaz de chat 1 a 1
│       │   └── ProfileEditorView.swift  # Editor de perfil y modo sigilo
│       └── Components/
│           ├── HUDTheme.swift           # Paleta Cyberpunk y formas compartidas
│           ├── TargetProfileCard.swift  # Tarjeta de perfil / señal cifrada
│           └── NearbyPeerDrawer.swift   # Panel desplegable de nodos cercanos
└── vector-chatTests/
    └── vector_chatTests.swift           # Pruebas unitarias con Swift Testing
```

### Protocolo `WirePacket`

```swift
enum WirePacket: Codable, Equatable, Sendable {
    case discoveryToken(Data)          // NIDiscoveryToken serializado
    case profile(UserProfile)          // Difusión / actualización del perfil
    case stealthState(isStealth: Bool) // Estado sigiloso a nivel de protocolo
    case chatMessage(ChatMessage)      // Mensaje de texto 1 a 1
    case chatAck(messageID: UUID)      // Confirmación de entrega
}
```

## 🚀 Inicio rápido

1. Abre `vector-chat.xcodeproj` en Xcode 16+.
2. **Simulador**: elige `iPhone 16` (o cualquier simulador iOS 17+/18+) y pulsa `Cmd + R` (el modo de simulación se inicia automáticamente).
3. **Dispositivo físico (cuenta Apple gratuita)**: asigna tu **Personal Team** (cambia el Bundle ID si hay conflicto), activa el **Modo de desarrollador** en iPhone, instala con `Cmd + R` y confía en el certificado en **Ajustes > General > Gestión de VPN y dispositivos**.
4. Concede los permisos de **Red local**, **Interacción cercana (UWB)**, **Cámara** (opcional, modo AR) y **Notificaciones**.

## 🤖 CI/CD e IPA sin firmar

El flujo de [`.github/workflows/ios-ci.yml`](../../.github/workflows/ios-ci.yml) funciona sin suscripción de pago de Apple Developer:

- **`build-and-test`** (automático al hacer push a `main`, `feat/**`, `fix/**`, tags `v*` o PR hacia `main`): ejecuta `xcodebuild test -only-testing:vector-chatTests` en un simulador de iPhone disponible.
- **`package-unsigned-ipa`** (manual mediante `workflow_dispatch` o tags `v*`): compila en `Release -sdk iphoneos` con `CODE_SIGNING_ALLOWED=NO` y sube `vector-chat-unsigned.ipa` como artefacto durante 30 días. Los evaluadores pueden instalarlo con **Sideloadly**, **AltStore** o **SideStore** usando una cuenta Apple gratuita (renovación cada 7 días).

## 🧪 Pruebas unitarias

Las pruebas están en `vector-chatTests/vector_chatTests.swift` (Swift Testing, 14 casos en `main`) y cubren `SpatialMath`, `TargetingEngine`, la codificación/decodificación de `WirePacket` y la persistencia y truncado de `LocalStore`.

```bash
xcodebuild test \
  -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:vector-chatTests
```

## ⚠️ Limitaciones conocidas de la plataforma

- iOS suspende `NISession` al pasar la app a segundo plano; ambos dispositivos deben mantener la app en primer plano para la medición UWB en vivo.
- El alcance de bloqueo UWB está configurado en 8 m (óptimo en interiores por debajo de 10 m sin obstáculos metálicos).
- `MultipeerConnectivity` admite hasta 8 sesiones simultáneas.
- Consulta [`docs/bottlenecks.md`](../bottlenecks.md) para más detalles técnicos y prioridades de mejora.

## 📄 Licencia

GNU General Public License v3.0 (GPL-3.0) — consulta [LICENSE](../../LICENSE).
