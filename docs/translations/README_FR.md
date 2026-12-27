# Vector Chat — Communication directionnelle par UWB

> Ce document est la traduction française de la [version en chinois traditionnel (`README_ZH-TW.md`)](README_ZH-TW.md), qui fait office de source principale.

Un MVP iOS hors ligne inspiré de *Cyberpunk 2077* (« regarder pour se connecter ») : en combinant l’Ultra Wideband d’Apple (`NearbyInteraction`), la mise à niveau par gravité (`CoreMotion`), l’assistance caméra `ARKit` (optionnelle) et le réseau pair-à-pair chiffré (`MultipeerConnectivity`), il suffit de **pointer votre iPhone vers une personne proche pour scanner son profil public et lancer un chat 1-à-1**.

**Langues** : 🇺🇸 [English](../../README.md) · 🇹🇼 [繁體中文](README_ZH-TW.md) · 🇯🇵 [日本語](README_JA.md) · 🇫🇷 [Français](README_FR.md) · 🇪🇸 [Español](README_ES.md)

## 📚 Documentation

- 🎯 [Vision produit et spécifications techniques (`docs/goal.md`)](../goal.md) — objectifs, spécifications MVP, protocole et feuille de route
- 🧭 [Flux d’exécution, tests et CI (`docs/workflow.md`)](../workflow.md) — diagrammes, tests sur compte Apple gratuit, CI/sideload et conventions Git
- 💼 [Stratégie produit et viabilité commerciale (`docs/strategy.md`)](../strategy.md) — positionnement, cas B2B/communautés/ancres, améliorations et métriques
- 🧱 [Goulots d’étranglement et analyse UX (`docs/bottlenecks.md`)](../bottlenecks.md) — limites en arrière-plan, gros paquets, limite de 8 pairs, énergie/NLOS et priorités

## ✨ Fonctionnalités clés

- **HUD Cyberpunk double mode**
  - **Scanner directionnel (par défaut)** : mode économe en énergie avec boussole horizontale, cercles radar 2m/4m/6m/8m, cône de verrouillage `±18°`, badge d’inclinaison, réticule de progression et retour haptique.
  - **HUD caméra AR (bascule en un geste)** : `ARSCNView` couplé à `NISession.setARSession(_:)` projetant les badges de profil sur l’image réelle (bascule automatiquement sur une grille virtuelle dans le Simulator).
- **Compensation d’inclinaison par gravité et verrouillage selon le mode**
  - `DeviceMotionService` lit la gravité à 20 Hz (`CoreMotion`) et projette les vecteurs UWB bruts dans un repère horizontal (`SpatialMath.levelDirection`), éliminant la distorsion d’azimut lorsque le téléphone est tenu incliné (35°–45°).
  - Le mode **SCAN (`.horizontal`)** verrouille selon l’azimut horizontal compensé et l’élévation mondiale ; le mode **AR (`.cameraAxis`)** verrouille selon l’angle 3D par rapport à l’axe réel de la caméra arrière.
  - Lissage exponentiel (`alpha = 0.35`), hystérésis `18°` acquisition / `26°` relâchement et délai `0.25s` avant changement de cible.
- **Guidage de convergence spatiale AR**
  - Écoute `NIAlgorithmConvergence` (`session(_:didUpdateAlgorithmConvergence:for:)`) et affiche des conseils de calibration dans le HUD AR (éclairage insuffisant, balayage horizontal/vertical, mouvement).
- **Profil public et mode furtif au niveau du protocole**
  - Personnalisation du pseudo, titre, statut, jusqu’à 3 tags, bio, icône et couleur néon.
  - L’activation du **mode furtif** stoppe la diffusion du profil au niveau du protocole : les pairs proches ne voient qu’un signal chiffré anonyme et ne peuvent pas démarrer de discussion.
- **Chat 1-à-1 entièrement hors ligne**
  - Sans serveur ni compte : chaque pair dispose de sa propre `MCSession` chiffrée échangeant des paquets JSON `WirePacket`.
  - Accusés de réception (`sending` / `delivered` / `failed`), compteur de non-lus, bannières HUD, notifications locales et persistance locale (jusqu’à 200 messages par pair).
- **Mode simulation intégré (avec inclinaison 3D réelle)**
  - S’active automatiquement sans matériel UWB (y compris dans le Simulator iOS), avec 3 cibles virtuelles (`V`, `Judy` et la cible furtive `Kira`), des curseurs de cap (`-90°` à `+90°`) et d’inclinaison (`0°` à `75°`) passant par le même pipeline de mise à niveau, un interrupteur de compensation ON/OFF, la calibration AR simulée et des réponses automatiques.

## 📱 Prérequis

- **Xcode** : 16.0 ou supérieur
- **iOS** : 17.0 ou supérieur
- **Matériel** : iPhone 11 ou plus récent (puce U1 / U2) pour l’UWB réel ; Simulator pris en charge en mode simulation
- **Compte Apple** : un compte Apple **gratuit** (Personal Team) suffit pour tester sur iPhone réel (`vector-chat.entitlements` est vide, aucune capability payante requise)

## 🏗️ Architecture

```text
.
├── .github/workflows/
│   └── ios-ci.yml                       # Tests automatisés et packaging IPA non signé
├── docs/
│   ├── goal.md                          # Vision produit et spécifications techniques
│   ├── workflow.md                      # Flux, tests, CI et conventions Git
│   ├── strategy.md                      # Stratégie et viabilité commerciale
│   ├── bottlenecks.md                   # Goulots d’étranglement et analyse UX
│   └── translations/                    # README multilingues (source : ZH-TW)
│       ├── README_ZH-TW.md              # Chinois traditionnel (source principale)
│       ├── README_JA.md                 # Japonais
│       ├── README_FR.md                 # Français
│       └── README_ES.md                 # Espagnol
├── vector-chat/
│   ├── App/
│   │   └── VectorChatApp.swift          # Point d’entrée @main (thème sombre)
│   ├── Models/
│   │   ├── UserProfile.swift            # Profil public et préréglages
│   │   ├── ChatMessage.swift            # Message et état de livraison
│   │   ├── WirePacket.swift             # Protocole JSON P2P
│   │   └── NearbyPeer.swift             # État du pair, données spatiales et convergence
│   ├── Core/
│   │   ├── AppLog.swift                 # Journaux os.Logger
│   │   ├── SpatialMath.swift            # Calculs UWB, mise à niveau, lissage et projection
│   │   ├── TargetingEngine.swift        # Machine à états de verrouillage et hystérésis
│   │   └── LocalStore.swift             # Persistance JSON UserDefaults
│   ├── Services/
│   │   ├── PeerTransport.swift          # Transport P2P multi-MCSession chiffré
│   │   ├── UWBRangingService.swift      # Télémétrie multi-NISession, convergence et AR
│   │   ├── DeviceMotionService.swift    # Flux de gravité CoreMotion (20 Hz)
│   │   ├── SimulationService.swift      # Cibles virtuelles, inclinaison et réponses auto
│   │   ├── NotificationService.swift    # Notifications locales
│   │   └── VectorChatCoordinator.swift  # Source unique d’état (@Observable @MainActor)
│   └── Views/
│       ├── RootHUDView.swift            # Conteneur principal, barre haute et bannières
│       ├── Scanner/
│       │   ├── DirectionalScannerView.swift # HUD radar directionnel par défaut
│       │   └── ARCameraHUDView.swift    # HUD caméra AR et vue virtuelle
│       ├── Chat/
│       │   ├── ChatRoomView.swift       # Interface de chat 1-à-1
│       │   └── ProfileEditorView.swift  # Éditeur de profil et mode furtif
│       └── Components/
│           ├── HUDTheme.swift           # Palette Cyberpunk et formes partagées
│           ├── TargetProfileCard.swift  # Carte de profil / signal furtif
│           └── NearbyPeerDrawer.swift   # Tiroir des nœuds proches
└── vector-chatTests/
    └── vector_chatTests.swift           # Tests unitaires Swift Testing
```

### Protocole `WirePacket`

```swift
enum WirePacket: Codable, Equatable, Sendable {
    case discoveryToken(Data)          // NIDiscoveryToken sérialisé
    case profile(UserProfile)          // Diffusion / mise à jour du profil
    case stealthState(isStealth: Bool) // État furtif au niveau du protocole
    case chatMessage(ChatMessage)      // Message texte 1-à-1
    case chatAck(messageID: UUID)      // Accusé de réception
}
```

## 🚀 Démarrage rapide

1. Ouvrez `vector-chat.xcodeproj` dans Xcode 16+.
2. **Simulateur** : sélectionnez `iPhone 16` (ou tout simulateur iOS 17+/18+) et appuyez sur `Cmd + R` (le mode simulation démarre automatiquement).
3. **Appareil réel (compte Apple gratuit)** : choisissez votre **Personal Team** (modifiez le Bundle ID en cas de conflit), activez le **Mode développeur** sur iPhone, installez avec `Cmd + R`, puis faites confiance au certificat dans **Réglages > Général > Gestion des VPN et de l’appareil**.
4. Autorisez **Réseau local**, **Interaction de proximité (UWB)**, **Appareil photo** (optionnel, mode AR) et **Notifications**.

## 🤖 CI/CD et IPA non signé

Le workflow [`.github/workflows/ios-ci.yml`](../../.github/workflows/ios-ci.yml) fonctionne sans abonnement Apple Developer payant :

- **`build-and-test`** (automatique sur push vers `main`, `feat/**`, `fix/**`, tags `v*` et PR vers `main`) : exécute `xcodebuild test -only-testing:vector-chatTests` sur un simulateur iPhone disponible.
- **`package-unsigned-ipa`** (manuel via `workflow_dispatch` ou tags `v*`) : compile en `Release -sdk iphoneos` avec `CODE_SIGNING_ALLOWED=NO` et publie `vector-chat-unsigned.ipa` (conservé 30 jours). Les testeurs peuvent l’installer avec **Sideloadly**, **AltStore** ou **SideStore** et un compte Apple gratuit (renouvellement tous les 7 jours).

## 🧪 Tests unitaires

Les tests se trouvent dans `vector-chatTests/vector_chatTests.swift` (Swift Testing, 14 tests sur `main`) et couvrent `SpatialMath`, `TargetingEngine`, la sérialisation `WirePacket` ainsi que la persistance et la troncature dans `LocalStore`.

```bash
xcodebuild test \
  -project vector-chat.xcodeproj \
  -scheme vector-chat \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:vector-chatTests
```

## ⚠️ Contraintes connues de la plateforme

- iOS suspend `NISession` lorsque l’application passe en arrière-plan ; les deux appareils doivent garder l’application au premier plan pour la télémétrie UWB en direct.
- La portée de verrouillage UWB est fixée à 8 m (optimale en intérieur sous 10 m sans obstacles métalliques).
- `MultipeerConnectivity` prend en charge jusqu’à 8 sessions simultanées.
- Voir [`docs/bottlenecks.md`](../bottlenecks.md) pour les détails techniques et priorités d’amélioration.

## 📄 Licence

GNU General Public License v3.0 (GPL-3.0) — voir [LICENSE](../../LICENSE).
