import Foundation
import simd

enum PeerLinkState: String, Equatable, Sendable {
    case discovered
    case connecting
    case connected
    case ranging
    case uwbSuspended
    case disconnected

    var label: String {
        switch self {
        case .discovered: return "DISCOVERED"
        case .connecting: return "LINKING"
        case .connected: return "P2P LINK"
        case .ranging: return "UWB LOCK"
        case .uwbSuspended: return "UWB PAUSED"
        case .disconnected: return "OFFLINE"
        }
    }
}

struct SpatialReading: Equatable, Sendable {
    var distance: Float?
    var direction: SIMD3<Float>?
    var worldPosition: SIMD3<Float>?
    var azimuthRadians: Float?
    var elevationRadians: Float?
    var offAxisRadians: Float?
    var updatedAt: Date
}

struct NearbyPeer: Identifiable, Equatable, Sendable {
    let id: String
    var fallbackName: String
    var profile: UserProfile?
    var isStealth: Bool
    var linkState: PeerLinkState
    var spatial: SpatialReading?
    var unreadCount: Int
    var isSimulated: Bool

    init(
        id: String,
        fallbackName: String,
        profile: UserProfile? = nil,
        isStealth: Bool = false,
        linkState: PeerLinkState = .discovered,
        spatial: SpatialReading? = nil,
        unreadCount: Int = 0,
        isSimulated: Bool = false
    ) {
        self.id = id
        self.fallbackName = fallbackName
        self.profile = profile
        self.isStealth = isStealth
        self.linkState = linkState
        self.spatial = spatial
        self.unreadCount = unreadCount
        self.isSimulated = isSimulated
    }

    var displayTitle: String {
        if isStealth {
            return "隱身訊號"
        }
        return profile?.nickname ?? fallbackName
    }

    var shortLabel: String {
        if isStealth {
            return "ENC"
        }
        return String(displayTitle.prefix(3)).uppercased()
    }

    var canInitiateChat: Bool {
        !isStealth && linkState != .disconnected
    }
}
