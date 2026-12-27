import Foundation

enum TargetingMode: Equatable, Sendable {
    /// Scanner HUD: judges lock by gravity-leveled horizontal azimuth and world elevation.
    case horizontal
    /// AR HUD: judges lock by 3D off-axis angle relative to the physical rear camera axis.
    case cameraAxis
}

struct TargetingConfig: Equatable, Sendable {
    var acquireHalfAngleDegrees: Float = 18
    var releaseHalfAngleDegrees: Float = 26
    var maxElevationDegrees: Float = 45
    var maxLockDistance: Float = 8.0
    var switchAdvantageDegrees: Float = 6
    var switchDwellSeconds: TimeInterval = 0.25
    var lockRampSeconds: TimeInterval = 0.22
    var staleTimeoutSeconds: TimeInterval = 1.5
}

struct TargetingSnapshot: Equatable, Sendable {
    var candidatePeerID: String?
    var lockedPeerID: String?
    var lockProgress: Double
    var didJustLock: Bool

    static let idle = TargetingSnapshot(
        candidatePeerID: nil,
        lockedPeerID: nil,
        lockProgress: 0,
        didJustLock: false
    )
}

struct TargetingEngine: Sendable {
    let config: TargetingConfig

    private var candidatePeerID: String?
    private var candidateSince: Date?
    private var lockedPeerID: String?
    private var switchChallengerID: String?
    private var switchChallengerSince: Date?

    init(config: TargetingConfig = TargetingConfig()) {
        self.config = config
    }

    mutating func reset() {
        candidatePeerID = nil
        candidateSince = nil
        lockedPeerID = nil
        switchChallengerID = nil
        switchChallengerSince = nil
    }

    mutating func update(
        peers: [NearbyPeer],
        mode: TargetingMode = .horizontal,
        now: Date = Date()
    ) -> TargetingSnapshot {
        let scored = peers.compactMap { peer -> (id: String, offAxisDeg: Float, distance: Float?)? in
            guard peer.linkState != .disconnected,
                  let spatial = peer.spatial,
                  now.timeIntervalSince(spatial.updatedAt) <= config.staleTimeoutSeconds else {
                return nil
            }

            if let distance = spatial.distance, distance > config.maxLockDistance {
                return nil
            }

            let angleDeg: Float
            switch mode {
            case .horizontal:
                guard let direction = spatial.direction else { return nil }
                let elevationDeg = abs(SpatialMath.degrees(spatial.elevationRadians ?? SpatialMath.elevation(of: direction)))
                guard elevationDeg <= config.maxElevationDegrees else {
                    return nil
                }
                let azRad = spatial.azimuthRadians ?? SpatialMath.azimuth(of: direction)
                angleDeg = abs(SpatialMath.degrees(azRad))

            case .cameraAxis:
                guard let camDir = spatial.rawDirection ?? spatial.direction else { return nil }
                angleDeg = SpatialMath.degrees(SpatialMath.offAxisAngle(of: camDir))
            }

            return (peer.id, angleDeg, spatial.distance)
        }

        let byID = Dictionary(uniqueKeysWithValues: scored.map { ($0.id, $0) })
        let bestAcquire = scored
            .filter { $0.offAxisDeg <= config.acquireHalfAngleDegrees }
            .min { lhs, rhs in
                if abs(lhs.offAxisDeg - rhs.offAxisDeg) > 0.5 {
                    return lhs.offAxisDeg < rhs.offAxisDeg
                }
                return (lhs.distance ?? Float.greatestFiniteMagnitude) < (rhs.distance ?? Float.greatestFiniteMagnitude)
            }

        // Case 1: Hold or release existing lock with hysteresis.
        if let currentLockedID = lockedPeerID {
            guard let currentMetrics = byID[currentLockedID],
                  currentMetrics.offAxisDeg <= config.releaseHalfAngleDegrees else {
                lockedPeerID = nil
                switchChallengerID = nil
                switchChallengerSince = nil
                return handleAcquisition(bestAcquire: bestAcquire, now: now)
            }

            if let challenger = bestAcquire,
               challenger.id != currentLockedID,
               challenger.offAxisDeg + config.switchAdvantageDegrees <= currentMetrics.offAxisDeg {
                if switchChallengerID == challenger.id, let since = switchChallengerSince {
                    if now.timeIntervalSince(since) >= config.switchDwellSeconds {
                        lockedPeerID = challenger.id
                        candidatePeerID = challenger.id
                        candidateSince = since
                        switchChallengerID = nil
                        switchChallengerSince = nil
                        return TargetingSnapshot(
                            candidatePeerID: challenger.id,
                            lockedPeerID: challenger.id,
                            lockProgress: 1.0,
                            didJustLock: true
                        )
                    }
                } else {
                    switchChallengerID = challenger.id
                    switchChallengerSince = now
                }
            } else {
                switchChallengerID = nil
                switchChallengerSince = nil
            }

            return TargetingSnapshot(
                candidatePeerID: currentLockedID,
                lockedPeerID: currentLockedID,
                lockProgress: 1.0,
                didJustLock: false
            )
        }

        // Case 2: No active lock — evaluate acquisition candidate.
        return handleAcquisition(bestAcquire: bestAcquire, now: now)
    }

    private mutating func handleAcquisition(
        bestAcquire: (id: String, offAxisDeg: Float, distance: Float?)?,
        now: Date
    ) -> TargetingSnapshot {
        guard let target = bestAcquire else {
            candidatePeerID = nil
            candidateSince = nil
            return .idle
        }

        if candidatePeerID != target.id {
            candidatePeerID = target.id
            candidateSince = now
        }

        let elapsed = max(0, now.timeIntervalSince(candidateSince ?? now))
        let ramp = max(0.001, config.lockRampSeconds)
        let progress = min(1.0, elapsed / ramp)

        if elapsed >= config.lockRampSeconds {
            lockedPeerID = target.id
            return TargetingSnapshot(
                candidatePeerID: target.id,
                lockedPeerID: target.id,
                lockProgress: 1.0,
                didJustLock: true
            )
        }

        return TargetingSnapshot(
            candidatePeerID: target.id,
            lockedPeerID: nil,
            lockProgress: progress,
            didJustLock: false
        )
    }
}
