import Foundation
import MultipeerConnectivity

@MainActor
final class PeerTransport: NSObject {
    private let serviceType = "vectorchat"
    private let maxConnectedPeers = 8
    private let maxConnectionAttempts = 5
    private let retryCooldown: TimeInterval = 5.0

    private var localPeerID: String = ""
    private var myMCPeerID: MCPeerID?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?

    private var sessionsByPeerID: [String: MCSession] = [:]
    private var peerIDByMCPeer: [MCPeerID: String] = [:]
    private var mcPeerByPeerID: [String: MCPeerID] = [:]
    private var fallbackNameByPeerID: [String: String] = [:]

    private var discoveredPeerIDs: Set<String> = []
    private var connectingPeerIDs: Set<String> = []
    private var connectedPeerIDs: Set<String> = []
    private var attemptCounts: [String: Int] = [:]
    private var lastAttemptTimes: [String: Date] = [:]

    var onPeerDiscovered: ((_ peerID: String, _ fallbackName: String) -> Void)?
    var onPeerConnecting: ((_ peerID: String) -> Void)?
    var onPeerConnected: ((_ peerID: String) -> Void)?
    var onPeerDisconnected: ((_ peerID: String) -> Void)?
    var onPacketReceived: ((_ peerID: String, _ packet: WirePacket) -> Void)?

    private(set) var isRunning = false

    func start(localPeerID: String, nickname: String) {
        stop()

        self.localPeerID = localPeerID
        let mcPeerID = MCPeerID(displayName: String(localPeerID.prefix(12)))
        self.myMCPeerID = mcPeerID

        let discoveryInfo: [String: String] = [
            "id": localPeerID,
            "name": String(nickname.prefix(24))
        ]

        let advertiser = MCNearbyServiceAdvertiser(
            peer: mcPeerID,
            discoveryInfo: discoveryInfo,
            serviceType: serviceType
        )
        advertiser.delegate = self
        self.advertiser = advertiser

        let browser = MCNearbyServiceBrowser(peer: mcPeerID, serviceType: serviceType)
        browser.delegate = self
        self.browser = browser

        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        isRunning = true
        AppLog.transport.info("PeerTransport started (localID: \(localPeerID.prefix(8), privacy: .public))")
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil

        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil

        for session in sessionsByPeerID.values {
            session.delegate = nil
            session.disconnect()
        }

        sessionsByPeerID.removeAll()
        peerIDByMCPeer.removeAll()
        mcPeerByPeerID.removeAll()
        fallbackNameByPeerID.removeAll()
        discoveredPeerIDs.removeAll()
        connectingPeerIDs.removeAll()
        connectedPeerIDs.removeAll()
        attemptCounts.removeAll()
        lastAttemptTimes.removeAll()
        myMCPeerID = nil
        isRunning = false
    }

    @discardableResult
    func send(_ packet: WirePacket, to peerID: String) -> Bool {
        guard let session = sessionsByPeerID[peerID],
              let targetMCPeer = mcPeerByPeerID[peerID],
              session.connectedPeers.contains(targetMCPeer) else {
            return false
        }

        do {
            let data = try packet.encode()
            try session.send(data, toPeers: [targetMCPeer], with: .reliable)
            return true
        } catch {
            AppLog.transport.error("Failed to send packet to \(peerID.prefix(8), privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func broadcast(_ packet: WirePacket) {
        for peerID in connectedPeerIDs {
            send(packet, to: peerID)
        }
    }

    func disconnect(peerID: String) {
        if let session = sessionsByPeerID.removeValue(forKey: peerID) {
            session.delegate = nil
            session.disconnect()
        }
        connectedPeerIDs.remove(peerID)
        connectingPeerIDs.remove(peerID)
        onPeerDisconnected?(peerID)
    }

    // MARK: - Internal helpers

    private func getOrCreateSession(for peerID: String, mcPeer: MCPeerID) -> MCSession? {
        if let existing = sessionsByPeerID[peerID] {
            return existing
        }
        guard let myMCPeerID else { return nil }
        let session = MCSession(peer: myMCPeerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        sessionsByPeerID[peerID] = session
        peerIDByMCPeer[mcPeer] = peerID
        mcPeerByPeerID[peerID] = mcPeer
        return session
    }

    private func canAttemptInvite(to peerID: String) -> Bool {
        guard !connectedPeerIDs.contains(peerID),
              !connectingPeerIDs.contains(peerID),
              connectedPeerIDs.count < maxConnectedPeers else {
            return false
        }

        if let count = attemptCounts[peerID], count >= maxConnectionAttempts {
            return false
        }

        if let lastTime = lastAttemptTimes[peerID],
           Date().timeIntervalSince(lastTime) < retryCooldown {
            return false
        }

        return true
    }

    private func recordAttempt(for peerID: String) {
        attemptCounts[peerID, default: 0] += 1
        lastAttemptTimes[peerID] = Date()
    }

    private func resetAttempts(for peerID: String) {
        attemptCounts.removeValue(forKey: peerID)
        lastAttemptTimes.removeValue(forKey: peerID)
    }

    private func resolvePeerID(for mcPeer: MCPeerID, context: Data? = nil) -> String {
        if let existing = peerIDByMCPeer[mcPeer] {
            return existing
        }
        if let context,
           let id = String(data: context, encoding: .utf8),
           !id.isEmpty {
            peerIDByMCPeer[mcPeer] = id
            mcPeerByPeerID[id] = mcPeer
            return id
        }
        return mcPeer.displayName
    }
}

// MARK: - MCNearbyServiceAdvertiserDelegate
extension PeerTransport: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        MainActor.assumeIsolated {
            let remoteID = resolvePeerID(for: peerID, context: context)
            guard remoteID != localPeerID,
                  !connectedPeerIDs.contains(remoteID),
                  connectedPeerIDs.count < maxConnectedPeers,
                  let session = getOrCreateSession(for: remoteID, mcPeer: peerID) else {
                invitationHandler(false, nil)
                return
            }

            connectingPeerIDs.insert(remoteID)
            resetAttempts(for: remoteID)
            onPeerConnecting?(remoteID)
            invitationHandler(true, session)
            AppLog.transport.info("Accepted invitation from \(remoteID.prefix(8), privacy: .public)")
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in
            AppLog.transport.error("Advertising failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - MCNearbyServiceBrowserDelegate
extension PeerTransport: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(
        _ browser: MCNearbyServiceBrowser,
        foundPeer peerID: MCPeerID,
        withDiscoveryInfo info: [String: String]?
    ) {
        let remoteID = info?["id"] ?? peerID.displayName
        let remoteName = info?["name"] ?? String(remoteID.prefix(8))

        Task { @MainActor [weak self] in
            guard let self, self.isRunning, remoteID != self.localPeerID else { return }

            self.peerIDByMCPeer[peerID] = remoteID
            self.mcPeerByPeerID[remoteID] = peerID
            self.fallbackNameByPeerID[remoteID] = remoteName
            self.discoveredPeerIDs.insert(remoteID)
            self.onPeerDiscovered?(remoteID, remoteName)

            guard self.localPeerID < remoteID,
                  self.canAttemptInvite(to: remoteID),
                  let session = self.getOrCreateSession(for: remoteID, mcPeer: peerID) else {
                return
            }

            self.connectingPeerIDs.insert(remoteID)
            self.recordAttempt(for: remoteID)
            self.onPeerConnecting?(remoteID)

            let context = Data(self.localPeerID.utf8)
            browser.invitePeer(peerID, to: session, withContext: context, timeout: 20)
            AppLog.transport.info("Invited peer \(remoteID.prefix(8), privacy: .public)")
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let remoteID = self.peerIDByMCPeer[peerID] ?? peerID.displayName
            // Keep active MCSession alive even if Bonjour advertisement briefly disappears.
            self.discoveredPeerIDs.remove(remoteID)
            AppLog.transport.debug("Bonjour lostPeer \(remoteID.prefix(8), privacy: .public)")
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in
            AppLog.transport.error("Browsing failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - MCSessionDelegate
extension PeerTransport: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let remoteID = self.peerIDByMCPeer[peerID] ?? peerID.displayName

            switch state {
            case .connecting:
                self.connectingPeerIDs.insert(remoteID)
                self.onPeerConnecting?(remoteID)

            case .connected:
                self.connectingPeerIDs.remove(remoteID)
                self.connectedPeerIDs.insert(remoteID)
                self.resetAttempts(for: remoteID)
                if let fallbackName = self.fallbackNameByPeerID[remoteID] {
                    self.onPeerDiscovered?(remoteID, fallbackName)
                }
                self.onPeerConnected?(remoteID)
                AppLog.transport.info("Connected peer \(remoteID.prefix(8), privacy: .public) (total: \(self.connectedPeerIDs.count))")

            case .notConnected:
                self.connectingPeerIDs.remove(remoteID)
                self.connectedPeerIDs.remove(remoteID)
                if self.sessionsByPeerID[remoteID] === session {
                    session.delegate = nil
                    self.sessionsByPeerID.removeValue(forKey: remoteID)
                }
                self.onPeerDisconnected?(remoteID)
                AppLog.transport.info("Disconnected peer \(remoteID.prefix(8), privacy: .public)")

            @unknown default:
                break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let remoteID = self.peerIDByMCPeer[peerID] ?? peerID.displayName
            do {
                let packet = try WirePacket.decode(data)
                self.onPacketReceived?(remoteID, packet)
            } catch {
                AppLog.transport.error("Failed to decode packet from \(remoteID.prefix(8), privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    nonisolated func session(
        _ session: MCSession,
        didReceive stream: InputStream,
        withName streamName: String,
        fromPeer peerID: MCPeerID
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {}
}
