import ARKit
import Foundation
import NearbyInteraction
import UIKit
import simd

@MainActor
final class UWBRangingService: NSObject {
    static var isHardwareSupported: Bool {
        NISession.deviceCapabilities.supportsPreciseDistanceMeasurement
    }

    static var supportsCameraAssistance: Bool {
        NISession.deviceCapabilities.supportsCameraAssistance
    }

    private var sessionsByPeerID: [String: NISession] = [:]
    private var configurationsByPeerID: [String: NINearbyPeerConfiguration] = [:]
    private var peerIDByToken: [NIDiscoveryToken: String] = [:]
    private var activeARSession: ARSession?
    private var foregroundObserver: NSObjectProtocol?

    var onSpatialUpdate: ((_ peerID: String, _ distance: Float?, _ direction: SIMD3<Float>?, _ worldPosition: SIMD3<Float>?) -> Void)?
    var onConvergenceUpdate: ((_ peerID: String, _ state: ConvergenceState) -> Void)?
    var onRangingLost: ((_ peerID: String, _ reason: NINearbyObject.RemovalReason) -> Void)?
    var onSessionSuspended: ((_ peerID: String) -> Void)?
    var onSessionInvalidated: ((_ peerID: String) -> Void)?
    var onPermissionDenied: (() -> Void)?
    var onForegroundRecoveryNeeded: ((_ peerIDs: [String]) -> Void)?

    override init() {
        super.init()
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleWillEnterForeground()
            }
        }
    }

    deinit {
        if let observer = foregroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func attachARSession(_ arSession: ARSession?) {
        activeARSession = arSession
        guard let arSession else { return }
        for session in sessionsByPeerID.values {
            session.setARSession(arSession)
        }
    }

    func prepareDiscoveryToken(for peerID: String) -> Data? {
        guard Self.isHardwareSupported else { return nil }
        let session = getOrCreateSession(for: peerID)
        guard let token = session.discoveryToken else {
            return nil
        }

        do {
            return try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
        } catch {
            AppLog.uwb.error("Failed to archive discovery token: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func startRanging(peerID: String, tokenData: Data) {
        guard Self.isHardwareSupported else { return }
        do {
            guard let peerToken = try NSKeyedUnarchiver.unarchivedObject(
                ofClass: NIDiscoveryToken.self,
                from: tokenData
            ) else {
                AppLog.uwb.error("Decoded discovery token was nil for \(peerID.prefix(8), privacy: .public)")
                return
            }

            let session = getOrCreateSession(for: peerID)
            peerIDByToken = peerIDByToken.filter { $0.value != peerID }
            peerIDByToken[peerToken] = peerID

            let config = NINearbyPeerConfiguration(peerToken: peerToken)
            if Self.supportsCameraAssistance {
                config.isCameraAssistanceEnabled = true
            }
            configurationsByPeerID[peerID] = config
            session.run(config)
            AppLog.uwb.info("Started UWB ranging for \(peerID.prefix(8), privacy: .public)")
        } catch {
            AppLog.uwb.error("Failed to decode discovery token for \(peerID.prefix(8), privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    func removePeer(_ peerID: String) {
        if let session = sessionsByPeerID.removeValue(forKey: peerID) {
            session.delegate = nil
            session.invalidate()
        }
        configurationsByPeerID.removeValue(forKey: peerID)
        peerIDByToken = peerIDByToken.filter { $0.value != peerID }
    }

    func stopAll() {
        for session in sessionsByPeerID.values {
            session.delegate = nil
            session.invalidate()
        }
        sessionsByPeerID.removeAll()
        configurationsByPeerID.removeAll()
        peerIDByToken.removeAll()
    }

    // MARK: - Helpers

    private func getOrCreateSession(for peerID: String) -> NISession {
        if let existing = sessionsByPeerID[peerID] {
            return existing
        }
        let session = NISession()
        session.delegate = self
        if let activeARSession {
            session.setARSession(activeARSession)
        }
        sessionsByPeerID[peerID] = session
        return session
    }

    private func peerID(for session: NISession) -> String? {
        sessionsByPeerID.first(where: { $0.value === session })?.key
    }

    private func handleWillEnterForeground() {
        let peerIDs = Array(configurationsByPeerID.keys)
        guard !peerIDs.isEmpty else { return }

        var needsRecovery: [String] = []
        for peerID in peerIDs {
            if let session = sessionsByPeerID[peerID], let config = configurationsByPeerID[peerID] {
                session.run(config)
            } else {
                needsRecovery.append(peerID)
            }
        }
        if !needsRecovery.isEmpty {
            onForegroundRecoveryNeeded?(needsRecovery)
        }
    }
}

// MARK: - NISessionDelegate
extension UWBRangingService: NISessionDelegate {
    nonisolated func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for object in nearbyObjects {
                guard let peerID = self.peerIDByToken[object.discoveryToken] else { continue }

                var worldPosition: SIMD3<Float>?
                if self.activeARSession != nil, let transform = session.worldTransform(for: object) {
                    let col = transform.columns.3
                    worldPosition = SIMD3<Float>(col.x, col.y, col.z)
                }

                self.onSpatialUpdate?(peerID, object.distance, object.direction, worldPosition)
            }
        }
    }

    nonisolated func session(
        _ session: NISession,
        didUpdateAlgorithmConvergence convergence: NIAlgorithmConvergence,
        for object: NINearbyObject?
    ) {
        let state = Self.mapConvergenceStatus(convergence.status)
        let token = object?.discoveryToken
        Task { @MainActor [weak self] in
            guard let self else { return }
            let targetPeerID: String?
            if let token {
                targetPeerID = self.peerIDByToken[token]
            } else {
                targetPeerID = self.peerID(for: session)
            }
            guard let targetPeerID else { return }
            self.onConvergenceUpdate?(targetPeerID, state)
        }
    }

    nonisolated func session(
        _ session: NISession,
        didRemove nearbyObjects: [NINearbyObject],
        reason: NINearbyObject.RemovalReason
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for object in nearbyObjects {
                guard let peerID = self.peerIDByToken[object.discoveryToken] else { continue }
                self.onRangingLost?(peerID, reason)
            }
        }
    }

    nonisolated func sessionWasSuspended(_ session: NISession) {
        Task { @MainActor [weak self] in
            guard let self, let peerID = self.peerID(for: session) else { return }
            self.onSessionSuspended?(peerID)
            AppLog.uwb.info("NISession suspended for \(peerID.prefix(8), privacy: .public)")
        }
    }

    nonisolated func sessionSuspensionEnded(_ session: NISession) {
        Task { @MainActor [weak self] in
            guard let self, let peerID = self.peerID(for: session) else { return }
            if let config = self.configurationsByPeerID[peerID] {
                session.run(config)
                AppLog.uwb.info("NISession resumed for \(peerID.prefix(8), privacy: .public)")
            }
        }
    }

    nonisolated func session(_ session: NISession, didInvalidateWith error: Error) {
        let nsError = error as NSError
        Task { @MainActor [weak self] in
            guard let self else { return }
            if nsError.domain == NIErrorDomain,
               nsError.code == NIError.Code.userDidNotAllow.rawValue {
                self.onPermissionDenied?()
            }

            guard let peerID = self.peerID(for: session) else { return }
            self.removePeer(peerID)
            self.onSessionInvalidated?(peerID)
            AppLog.uwb.error("NISession invalidated for \(peerID.prefix(8), privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated private static func mapConvergenceStatus(_ status: NIAlgorithmConvergenceStatus) -> ConvergenceState {
        switch status {
        case .unknown:
            return .unknown
        case .converged:
            return .converged
        case .notConverged(let reasons):
            let hints = reasons.map { reason -> String in
                switch reason {
                case .insufficientLighting:
                    return "環境光線不足，請移至較明亮處"
                case .insufficientHorizontalSweep:
                    return "請左右水平輕移裝置以校準"
                case .insufficientVerticalSweep:
                    return "請上下微幅掃視以校準"
                case .insufficientMovement:
                    return "請稍微移動裝置以協助收斂"
                default:
                    return "正在校準空間定位..."
                }
            }
            return .notConverged(hints: hints.isEmpty ? ["正在校準空間定位..."] : hints)
        @unknown default:
            return .unknown
        }
    }
}
