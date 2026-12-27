import ARKit
import Foundation
import NearbyInteraction
import Observation
import UIKit

enum HUDMode: String, CaseIterable, Identifiable {
    case scanner
    case arCamera

    var id: String { rawValue }

    var label: String {
        switch self {
        case .scanner: return "SCAN"
        case .arCamera: return "AR"
        }
    }

    var systemImage: String {
        switch self {
        case .scanner: return "scope"
        case .arCamera: return "camera.viewfinder"
        }
    }
}

struct IncomingBanner: Identifiable, Equatable {
    let id = UUID()
    let peerID: String
    let senderName: String
    let text: String
}

@Observable
@MainActor
final class VectorChatCoordinator {
    let localPeerID: String

    var hudMode: HUDMode = .scanner
    var localProfile: UserProfile
    var isStealth: Bool
    var isSimulationMode: Bool
    var simulatedHeadingDegrees: Double = 0 {
        didSet {
            simulation.headingDegrees = simulatedHeadingDegrees
        }
    }
    var simulatedPitchDegrees: Double = 35 {
        didSet {
            simulation.pitchDegrees = simulatedPitchDegrees
        }
    }
    var isTiltCompensationEnabled: Bool = true
    var currentGravity: SIMD3<Float> = SIMD3<Float>(0, -1, 0)

    var peers: [String: NearbyPeer] = [:]
    var targeting: TargetingSnapshot = .idle
    var manualSelectedPeerID: String?
    var activeChatPeerID: String?
    var chatMessages: [String: [ChatMessage]] = [:]
    var incomingBanner: IncomingBanner?
    var permissionWarning: String?
    var isUWBSupported: Bool { UWBRangingService.isHardwareSupported }

    private let store: LocalStore
    private let transport = PeerTransport()
    private let uwb = UWBRangingService()
    private let motion = DeviceMotionService()
    private let simulation = SimulationService()
    private let notifications = NotificationService()
    private var targetingEngine = TargetingEngine()
    private var lockHaptic = UIImpactFeedbackGenerator(style: .medium)
    private var messageHaptic = UINotificationFeedbackGenerator()

    private var maintenanceTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?
    private var recoveryAttemptsByPeerID: [String: Int] = [:]
    private var hasStarted = false

    init(store: LocalStore = LocalStore()) {
        self.store = store
        let peerID = store.loadOrCreateLocalPeerID()
        self.localPeerID = peerID
        self.localProfile = store.loadProfile(for: peerID)
        self.isStealth = store.loadStealthState()
        self.chatMessages = store.loadChatHistories()
        self.isSimulationMode = !UWBRangingService.isHardwareSupported

        wireCallbacks()
    }

    var sortedPeers: [NearbyPeer] {
        peers.values.sorted { lhs, rhs in
            if lhs.id == targeting.lockedPeerID { return true }
            if rhs.id == targeting.lockedPeerID { return false }
            let lDist = lhs.spatial?.distance ?? Float.greatestFiniteMagnitude
            let rDist = rhs.spatial?.distance ?? Float.greatestFiniteMagnitude
            if abs(lDist - rDist) > 0.05 {
                return lDist < rDist
            }
            return lhs.displayTitle < rhs.displayTitle
        }
    }

    var totalUnreadCount: Int {
        peers.values.reduce(0) { $0 + $1.unreadCount }
    }

    var activePeerForHUD: NearbyPeer? {
        if let manualID = manualSelectedPeerID, let peer = peers[manualID] {
            return peer
        }
        if let lockedID = targeting.lockedPeerID, let peer = peers[lockedID] {
            return peer
        }
        return nil
    }

    var isActivePeerManualSelection: Bool {
        guard let manualID = manualSelectedPeerID else { return false }
        return peers[manualID] != nil && targeting.lockedPeerID != manualID
    }

    var currentPitchDegrees: Float {
        SpatialMath.pitchDegrees(fromGravity: currentGravity)
    }

    var isARConverged: Bool {
        let activePeers = peers.values.filter { $0.linkState != .disconnected }
        guard !activePeers.isEmpty else { return false }
        return activePeers.contains { $0.convergence.isConverged }
    }

    var activeConvergenceHint: String? {
        guard hudMode == .arCamera else { return nil }
        if let activeID = activePeerForHUD?.id,
           let hint = peers[activeID]?.convergence.primaryHint {
            return hint
        }
        return sortedPeers.compactMap { $0.convergence.primaryHint }.first
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        lockHaptic.prepare()
        notifications.requestAuthorization()

        if isSimulationMode {
            startSimulation()
        } else {
            startRealHardware()
        }

        startMaintenanceLoop()
    }

    func stop() {
        hasStarted = false
        maintenanceTask?.cancel()
        maintenanceTask = nil
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        transport.stop()
        uwb.stopAll()
        motion.stop()
        simulation.stop()
    }

    func restart() {
        stop()
        peers.removeAll()
        targetingEngine.reset()
        targeting = .idle
        manualSelectedPeerID = nil
        recoveryAttemptsByPeerID.removeAll()
        permissionWarning = nil
        start()
    }

    func setSimulationMode(_ enabled: Bool) {
        guard enabled != isSimulationMode else { return }
        isSimulationMode = enabled
        restart()
    }

    func setHUDMode(_ mode: HUDMode) {
        hudMode = mode
        simulation.isARModeActive = (mode == .arCamera)
        if mode == .scanner {
            uwb.attachARSession(nil)
        }
        refreshTargeting()
    }

    func triggerSimulatedARCalibration() {
        simulation.markARCalibrated()
    }

    func attachARSession(_ arSession: ARSession?) {
        uwb.attachARSession(arSession)
    }

    func toggleStealth() {
        isStealth.toggle()
        store.saveStealthState(isStealth)
        if !isSimulationMode {
            if isStealth {
                transport.broadcast(.stealthState(isStealth: true))
            } else {
                transport.broadcast(.stealthState(isStealth: false))
                transport.broadcast(.profile(localProfile))
            }
        }
    }

    func updateProfile(_ updated: UserProfile) {
        let normalized = updated.normalized()
        localProfile = normalized
        store.saveProfile(normalized)
        if !isStealth && !isSimulationMode {
            transport.broadcast(.profile(normalized))
        }
    }

    func selectPeerManually(_ peerID: String?) {
        manualSelectedPeerID = peerID
    }

    func openChat(with peerID: String) {
        guard let peer = peers[peerID], !peer.isStealth else { return }
        activeChatPeerID = peerID
        if var updatedPeer = peers[peerID] {
            updatedPeer.unreadCount = 0
            peers[peerID] = updatedPeer
        }
        if incomingBanner?.peerID == peerID {
            incomingBanner = nil
        }
    }

    func closeChat() {
        activeChatPeerID = nil
    }

    func messages(for peerID: String) -> [ChatMessage] {
        chatMessages[peerID] ?? []
    }

    func clearChat(for peerID: String) {
        chatMessages.removeValue(forKey: peerID)
        store.clearHistory(for: peerID)
    }

    func sendMessage(_ rawText: String, to peerID: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let peer = peers[peerID],
              !peer.isStealth else {
            return
        }

        var message = ChatMessage(
            senderID: localPeerID,
            recipientID: peerID,
            text: text,
            timestamp: Date(),
            deliveryState: .sending
        )

        if peer.isSimulated {
            appendMessage(message, peerID: peerID)
            simulation.handleOutgoingMessage(message, recipientID: peerID)
        } else {
            let sent = transport.send(.chatMessage(message), to: peerID)
            if !sent {
                message.deliveryState = .failed
            }
            appendMessage(message, peerID: peerID)
        }
    }

    func dismissIncomingBanner() {
        bannerDismissTask?.cancel()
        incomingBanner = nil
    }

    // MARK: - Private wiring

    private func startRealHardware() {
        permissionWarning = nil
        simulation.stop()
        motion.start()
        transport.start(localPeerID: localPeerID, nickname: isStealth ? "Stealth" : localProfile.nickname)
    }

    private func startSimulation() {
        transport.stop()
        uwb.stopAll()
        motion.stop()
        peers.removeAll()
        targetingEngine.reset()
        targeting = .idle
        simulation.headingDegrees = simulatedHeadingDegrees
        simulation.pitchDegrees = simulatedPitchDegrees
        simulation.isARModeActive = (hudMode == .arCamera)
        simulation.start()
    }

    private func startMaintenanceLoop() {
        maintenanceTask?.cancel()
        maintenanceTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled else { break }
                self.refreshTargeting()
                self.cleanupStaleDisconnectedPeers()
            }
        }
    }

    private func wireCallbacks() {
        transport.onPeerDiscovered = { [weak self] peerID, fallbackName in
            self?.handlePeerDiscovered(peerID: peerID, fallbackName: fallbackName)
        }
        transport.onPeerConnecting = { [weak self] peerID in
            self?.updatePeerLinkState(peerID: peerID, state: .connecting)
        }
        transport.onPeerConnected = { [weak self] peerID in
            self?.handlePeerConnected(peerID: peerID)
        }
        transport.onPeerDisconnected = { [weak self] peerID in
            self?.handlePeerDisconnected(peerID: peerID)
        }
        transport.onPacketReceived = { [weak self] peerID, packet in
            self?.handlePacket(packet, from: peerID)
        }

        uwb.onSpatialUpdate = { [weak self] peerID, distance, direction, worldPosition in
            self?.handleSpatialUpdate(peerID: peerID, distance: distance, direction: direction, worldPosition: worldPosition)
        }
        uwb.onConvergenceUpdate = { [weak self] peerID, state in
            guard let self, var peer = self.peers[peerID] else { return }
            peer.convergence = state
            self.peers[peerID] = peer
        }
        uwb.onRangingLost = { [weak self] peerID, _ in
            guard let self, var peer = self.peers[peerID] else { return }
            peer.spatial = nil
            if peer.linkState == .ranging {
                peer.linkState = .connected
            }
            self.peers[peerID] = peer
            self.refreshTargeting()
        }
        uwb.onSessionSuspended = { [weak self] peerID in
            self?.updatePeerLinkState(peerID: peerID, state: .uwbSuspended)
        }
        uwb.onSessionInvalidated = { [weak self] peerID in
            self?.handleUWBSessionInvalidated(peerID: peerID)
        }
        uwb.onPermissionDenied = { [weak self] in
            self?.permissionWarning = "尚未允許「附近互動 (UWB)」權限，請至系統設定開啟以使用指向鎖定。"
        }
        uwb.onForegroundRecoveryNeeded = { [weak self] peerIDs in
            guard let self else { return }
            for peerID in peerIDs {
                self.exchangeDiscoveryToken(with: peerID)
            }
        }

        motion.onGravityUpdate = { [weak self] gravity in
            self?.currentGravity = gravity
        }

        simulation.onSamplesTick = { [weak self] samples, gravity in
            self?.handleSimulatedTick(samples, gravity: gravity)
        }
        simulation.onMessageDelivered = { [weak self] peerID, messageID in
            self?.markMessageDelivered(peerID: peerID, messageID: messageID)
        }
        simulation.onSimulatedReply = { [weak self] reply in
            self?.handleIncomingChatMessage(reply, from: reply.senderID)
        }
    }

    private func handlePeerDiscovered(peerID: String, fallbackName: String) {
        if var existing = peers[peerID] {
            existing.fallbackName = fallbackName
            peers[peerID] = existing
        } else {
            peers[peerID] = NearbyPeer(
                id: peerID,
                fallbackName: fallbackName,
                linkState: .discovered
            )
        }
    }

    private func handlePeerConnected(peerID: String) {
        recoveryAttemptsByPeerID[peerID] = 0
        if var peer = peers[peerID] {
            peer.linkState = .connected
            peers[peerID] = peer
        } else {
            peers[peerID] = NearbyPeer(
                id: peerID,
                fallbackName: String(peerID.prefix(8)),
                linkState: .connected
            )
        }

        if isStealth {
            transport.send(.stealthState(isStealth: true), to: peerID)
        } else {
            transport.send(.stealthState(isStealth: false), to: peerID)
            transport.send(.profile(localProfile), to: peerID)
        }

        exchangeDiscoveryToken(with: peerID)
    }

    private func handlePeerDisconnected(peerID: String) {
        uwb.removePeer(peerID)
        guard var peer = peers[peerID] else { return }
        peer.linkState = .disconnected
        peer.spatial = nil
        peers[peerID] = peer
        if manualSelectedPeerID == peerID {
            manualSelectedPeerID = nil
        }
        refreshTargeting()
    }

    private func updatePeerLinkState(peerID: String, state: PeerLinkState) {
        guard var peer = peers[peerID] else { return }
        peer.linkState = state
        peers[peerID] = peer
    }

    private func exchangeDiscoveryToken(with peerID: String) {
        guard let tokenData = uwb.prepareDiscoveryToken(for: peerID) else { return }
        transport.send(.discoveryToken(tokenData), to: peerID)
    }

    private func handleUWBSessionInvalidated(peerID: String) {
        guard let peer = peers[peerID], peer.linkState != .disconnected else { return }
        let attempts = recoveryAttemptsByPeerID[peerID, default: 0]
        guard attempts < 3 else {
            updatePeerLinkState(peerID: peerID, state: .connected)
            return
        }
        recoveryAttemptsByPeerID[peerID] = attempts + 1
        updatePeerLinkState(peerID: peerID, state: .connected)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, let current = self.peers[peerID], current.linkState != .disconnected else { return }
            self.exchangeDiscoveryToken(with: peerID)
        }
    }

    private func handlePacket(_ packet: WirePacket, from peerID: String) {
        switch packet {
        case .discoveryToken(let data):
            uwb.startRanging(peerID: peerID, tokenData: data)

        case .profile(let profile):
            var peer = peers[peerID] ?? NearbyPeer(
                id: peerID,
                fallbackName: profile.nickname,
                linkState: .connected
            )
            if !peer.isStealth {
                peer.profile = profile
                peer.fallbackName = profile.nickname
            }
            peers[peerID] = peer

        case .stealthState(let remoteStealth):
            var peer = peers[peerID] ?? NearbyPeer(
                id: peerID,
                fallbackName: String(peerID.prefix(8)),
                linkState: .connected
            )
            peer.isStealth = remoteStealth
            if remoteStealth {
                peer.profile = nil
            }
            peers[peerID] = peer

        case .chatMessage(let message):
            handleIncomingChatMessage(message, from: peerID)
            transport.send(.chatAck(messageID: message.id), to: peerID)

        case .chatAck(let messageID):
            markMessageDelivered(peerID: peerID, messageID: messageID)
        }
    }

    private func handleSpatialUpdate(
        peerID: String,
        distance: Float?,
        direction: SIMD3<Float>?,
        worldPosition: SIMD3<Float>?
    ) {
        var peer = peers[peerID] ?? NearbyPeer(
            id: peerID,
            fallbackName: String(peerID.prefix(8)),
            linkState: .ranging
        )

        let smoothedDistance = distance.map {
            SpatialMath.smoothDistance(previous: peer.spatial?.distance, current: $0)
        } ?? peer.spatial?.distance

        let smoothedRawDirection = direction.map {
            SpatialMath.smoothDirection(previous: peer.spatial?.rawDirection, current: $0)
        } ?? peer.spatial?.rawDirection

        let effectiveDirection = smoothedRawDirection.map { raw in
            isTiltCompensationEnabled
                ? SpatialMath.levelDirection(raw, gravity: currentGravity)
                : raw
        }

        let az = effectiveDirection.map { SpatialMath.azimuth(of: $0) }
        let el = effectiveDirection.map { SpatialMath.elevation(of: $0) }
        let offAxis = effectiveDirection.map { SpatialMath.offAxisAngle(of: $0) }

        peer.spatial = SpatialReading(
            distance: smoothedDistance,
            direction: effectiveDirection,
            rawDirection: smoothedRawDirection,
            worldPosition: worldPosition,
            azimuthRadians: az,
            elevationRadians: el,
            offAxisRadians: offAxis,
            updatedAt: Date()
        )
        peer.linkState = .ranging
        peers[peerID] = peer
        refreshTargeting()
    }

    private func handleSimulatedTick(_ samples: [SimulationService.SimulatedSample], gravity: SIMD3<Float>) {
        currentGravity = gravity
        let now = Date()

        for sample in samples {
            var peer = peers[sample.id] ?? NearbyPeer(
                id: sample.id,
                fallbackName: sample.isStealth ? "隱身訊號" : sample.profile.nickname,
                profile: sample.isStealth ? nil : sample.profile,
                isStealth: sample.isStealth,
                linkState: .ranging,
                isSimulated: true
            )

            let smoothedDistance = SpatialMath.smoothDistance(previous: peer.spatial?.distance, current: sample.distance)
            let smoothedRaw = SpatialMath.smoothDirection(previous: peer.spatial?.rawDirection, current: sample.rawDirection)
            let effectiveDirection = isTiltCompensationEnabled
                ? SpatialMath.levelDirection(smoothedRaw, gravity: gravity)
                : smoothedRaw

            peer.spatial = SpatialReading(
                distance: smoothedDistance,
                direction: effectiveDirection,
                rawDirection: smoothedRaw,
                worldPosition: nil,
                azimuthRadians: SpatialMath.azimuth(of: effectiveDirection),
                elevationRadians: SpatialMath.elevation(of: effectiveDirection),
                offAxisRadians: SpatialMath.offAxisAngle(of: effectiveDirection),
                updatedAt: now
            )
            peer.convergence = sample.convergence
            peer.linkState = .ranging
            peer.isSimulated = true
            peers[sample.id] = peer
        }
        refreshTargeting()
    }

    private func refreshTargeting() {
        let mode: TargetingMode = (hudMode == .arCamera) ? .cameraAxis : .horizontal
        let snapshot = targetingEngine.update(peers: Array(peers.values), mode: mode, now: Date())
        targeting = snapshot
        if snapshot.didJustLock {
            lockHaptic.impactOccurred()
            lockHaptic.prepare()
        }
    }

    private func cleanupStaleDisconnectedPeers() {
        let now = Date()
        let staleIDs = peers.compactMap { id, peer -> String? in
            guard !peer.isSimulated, peer.linkState == .disconnected else { return nil }
            let lastUpdate = peer.spatial?.updatedAt ?? .distantPast
            return now.timeIntervalSince(lastUpdate) > 30 ? id : nil
        }
        for id in staleIDs {
            peers.removeValue(forKey: id)
        }
    }

    private func appendMessage(_ message: ChatMessage, peerID: String) {
        var list = chatMessages[peerID] ?? []
        list.append(message)
        if list.count > LocalStore.maxMessagesPerPeer {
            list = Array(list.suffix(LocalStore.maxMessagesPerPeer))
        }
        chatMessages[peerID] = list
        store.saveChatHistories(chatMessages)
    }

    private func markMessageDelivered(peerID: String, messageID: UUID) {
        guard var list = chatMessages[peerID],
              let idx = list.firstIndex(where: { $0.id == messageID }) else {
            return
        }
        list[idx].deliveryState = .delivered
        chatMessages[peerID] = list
        store.saveChatHistories(chatMessages)
    }

    private func handleIncomingChatMessage(_ message: ChatMessage, from peerID: String) {
        var stored = message
        stored.deliveryState = .delivered
        appendMessage(stored, peerID: peerID)

        if activeChatPeerID != peerID {
            if var peer = peers[peerID] {
                peer.unreadCount += 1
                peers[peerID] = peer
            }

            let senderName = peers[peerID]?.displayTitle ?? "附近節點"
            messageHaptic.notificationOccurred(.success)
            showIncomingBanner(peerID: peerID, senderName: senderName, text: message.text)
            notifications.postIncomingMessage(from: senderName, text: message.text, peerID: peerID)
        }
    }

    private func showIncomingBanner(peerID: String, senderName: String, text: String) {
        bannerDismissTask?.cancel()
        incomingBanner = IncomingBanner(peerID: peerID, senderName: senderName, text: text)
        bannerDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.incomingBanner = nil
        }
    }
}
