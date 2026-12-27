import Foundation
import simd
import Testing
@testable import vector_chat

private func approx(_ a: Float, _ b: Float, tolerance: Float = 0.01) -> Bool {
    abs(a - b) <= tolerance
}

private func makePeer(
    id: String,
    azimuthDeg: Float,
    elevationDeg: Float = 0,
    distance: Float? = 2.0,
    updatedAt: Date = Date(),
    linkState: PeerLinkState = .ranging
) -> NearbyPeer {
    let az = SpatialMath.radians(azimuthDeg)
    let el = SpatialMath.radians(elevationDeg)
    let dir = SpatialMath.normalized(SIMD3<Float>(
        sin(az) * cos(el),
        sin(el),
        -cos(az) * cos(el)
    ))
    let spatial = SpatialReading(
        distance: distance,
        direction: dir,
        worldPosition: nil,
        azimuthRadians: SpatialMath.azimuth(of: dir),
        elevationRadians: SpatialMath.elevation(of: dir),
        offAxisRadians: SpatialMath.offAxisAngle(of: dir),
        updatedAt: updatedAt
    )
    return NearbyPeer(
        id: id,
        fallbackName: id,
        linkState: linkState,
        spatial: spatial
    )
}

@Suite("SpatialMath")
struct SpatialMathTests {
    @Test func forwardRightLeftBehindAngles() {
        let forward = SIMD3<Float>(0, 0, -1)
        #expect(approx(SpatialMath.degrees(SpatialMath.azimuth(of: forward)), 0))
        #expect(approx(SpatialMath.degrees(SpatialMath.elevation(of: forward)), 0))
        #expect(approx(SpatialMath.degrees(SpatialMath.offAxisAngle(of: forward)), 0))

        let right = SIMD3<Float>(1, 0, 0)
        #expect(approx(SpatialMath.degrees(SpatialMath.azimuth(of: right)), 90))
        #expect(approx(SpatialMath.degrees(SpatialMath.offAxisAngle(of: right)), 90))

        let left = SIMD3<Float>(-1, 0, 0)
        #expect(approx(SpatialMath.degrees(SpatialMath.azimuth(of: left)), -90))

        let behind = SIMD3<Float>(0, 0, 1)
        #expect(approx(abs(SpatialMath.degrees(SpatialMath.azimuth(of: behind))), 180))
        #expect(approx(SpatialMath.degrees(SpatialMath.offAxisAngle(of: behind)), 180))
    }

    @Test func radarOffsetMappingAndClamp() {
        let forward = SpatialMath.radarOffset(distance: 4, direction: SIMD3<Float>(0, 0, -1), maxRange: 8, radarRadius: 100)
        #expect(abs(forward.x) < 0.01)
        #expect(abs(forward.y + 50) < 0.01) // straight ahead (-z) maps upward (-y)

        let right = SpatialMath.radarOffset(distance: 4, direction: SIMD3<Float>(1, 0, 0), maxRange: 8, radarRadius: 100)
        #expect(abs(right.x - 50) < 0.01)
        #expect(abs(right.y) < 0.01)

        let clamped = SpatialMath.radarOffset(distance: 20, direction: SIMD3<Float>(1, 0, -1), maxRange: 8, radarRadius: 100)
        #expect(abs(hypot(clamped.x, clamped.y) - 100) < 0.5)
    }

    @Test func fallbackViewportRejectsBehindTarget() {
        let behind = SpatialMath.fallbackViewportPoint(
            azimuth: SpatialMath.radians(170),
            elevation: 0,
            viewportSize: CGSize(width: 400, height: 600)
        )
        #expect(behind == nil)

        let center = SpatialMath.fallbackViewportPoint(
            azimuth: 0,
            elevation: 0,
            viewportSize: CGSize(width: 400, height: 600)
        )
        #expect(center != nil)
        if let center {
            #expect(abs(center.x - 200) < 0.1)
            #expect(abs(center.y - 300) < 0.1)
        }
    }

    @Test func smoothDirectionStaysUnitAndConverges() {
        let prev = SIMD3<Float>(0, 0, -1)
        let target = SpatialMath.normalized(SIMD3<Float>(1, 0, -1))
        let smoothed = SpatialMath.smoothDirection(previous: prev, current: target, alpha: 0.5)
        #expect(approx(simd_length(smoothed), 1.0, tolerance: 0.001))
        #expect(smoothed.x > 0 && smoothed.z < 0)
    }
}

@Suite("TargetingEngine")
struct TargetingEngineTests {
    @Test func acquiresAfterRampAndEmitsDidJustLockOnce() {
        var engine = TargetingEngine()
        let t0 = Date(timeIntervalSince1970: 1000)

        let peer = makePeer(id: "a", azimuthDeg: 10, distance: 2.0, updatedAt: t0)
        let first = engine.update(peers: [peer], now: t0)
        #expect(first.candidatePeerID == "a")
        #expect(first.lockedPeerID == nil)
        #expect(!first.didJustLock)

        let tLock = t0.addingTimeInterval(0.25)
        let locked = engine.update(peers: [makePeer(id: "a", azimuthDeg: 10, distance: 2.0, updatedAt: tLock)], now: tLock)
        #expect(locked.lockedPeerID == "a")
        #expect(locked.lockProgress == 1.0)
        #expect(locked.didJustLock)

        let tHold = tLock.addingTimeInterval(0.1)
        let held = engine.update(peers: [makePeer(id: "a", azimuthDeg: 10, distance: 2.0, updatedAt: tHold)], now: tHold)
        #expect(held.lockedPeerID == "a")
        #expect(!held.didJustLock)
    }

    @Test func hysteresisPreventsJitterAtBoundary() {
        var engine = TargetingEngine()
        let t0 = Date(timeIntervalSince1970: 2000)
        _ = engine.update(peers: [makePeer(id: "a", azimuthDeg: 5, updatedAt: t0)], now: t0)
        let t1 = t0.addingTimeInterval(0.3)
        let locked = engine.update(peers: [makePeer(id: "a", azimuthDeg: 5, updatedAt: t1)], now: t1)
        #expect(locked.lockedPeerID == "a")

        // 22° is outside acquire (18°) but inside release (26°) -> stays locked
        let t2 = t1.addingTimeInterval(0.1)
        let stillLocked = engine.update(peers: [makePeer(id: "a", azimuthDeg: 22, updatedAt: t2)], now: t2)
        #expect(stillLocked.lockedPeerID == "a")

        // 30° is outside release (26°) -> unlocks
        let t3 = t2.addingTimeInterval(0.1)
        let released = engine.update(peers: [makePeer(id: "a", azimuthDeg: 30, updatedAt: t3)], now: t3)
        #expect(released.lockedPeerID == nil)
    }

    @Test func switchesOnlyAfterAdvantageAndDwell() {
        var engine = TargetingEngine()
        let t0 = Date(timeIntervalSince1970: 3000)
        _ = engine.update(peers: [makePeer(id: "a", azimuthDeg: 12, updatedAt: t0)], now: t0)
        let t1 = t0.addingTimeInterval(0.3)
        _ = engine.update(peers: [makePeer(id: "a", azimuthDeg: 12, updatedAt: t1)], now: t1)

        // Peer B at 2° has 10° advantage (> 6°), starts dwell
        let t2 = t1.addingTimeInterval(0.1)
        let beforeDwell = engine.update(peers: [
            makePeer(id: "a", azimuthDeg: 12, updatedAt: t2),
            makePeer(id: "b", azimuthDeg: 2, updatedAt: t2)
        ], now: t2)
        #expect(beforeDwell.lockedPeerID == "a")

        let t3 = t2.addingTimeInterval(0.3)
        let afterDwell = engine.update(peers: [
            makePeer(id: "a", azimuthDeg: 12, updatedAt: t3),
            makePeer(id: "b", azimuthDeg: 2, updatedAt: t3)
        ], now: t3)
        #expect(afterDwell.lockedPeerID == "b")
        #expect(afterDwell.didJustLock)
    }

    @Test func ignoresOutOfRangeTargets() {
        var engine = TargetingEngine()
        let t0 = Date(timeIntervalSince1970: 4000)
        let far = makePeer(id: "far", azimuthDeg: 0, distance: 12.0, updatedAt: t0)
        let snap = engine.update(peers: [far], now: t0.addingTimeInterval(0.5))
        #expect(snap.candidatePeerID == nil)
        #expect(snap.lockedPeerID == nil)
    }
}

@Suite("WirePacket & LocalStore")
struct WirePacketAndStoreTests {
    @Test func wirePacketRoundTrip() throws {
        let now = Date(timeIntervalSince1970: 1_735_000_000)
        let profile = UserProfile(
            id: "peer-1",
            nickname: "V",
            title: "Netrunner",
            statusText: "Scanning",
            tags: ["UWB", "Swift"],
            bio: "Hello Night City",
            avatarSymbol: "cpu.fill",
            accentHex: "#00F0FF",
            updatedAt: now
        )
        let msg = ChatMessage(
            id: UUID(),
            senderID: "peer-1",
            recipientID: "peer-2",
            text: "Ping!",
            timestamp: now,
            deliveryState: .sending
        )
        let packets: [WirePacket] = [
            .discoveryToken(Data([1, 2, 3, 4])),
            .profile(profile),
            .stealthState(isStealth: true),
            .chatMessage(msg),
            .chatAck(messageID: msg.id)
        ]

        for packet in packets {
            let encoded = try packet.encode()
            let decoded = try WirePacket.decode(encoded)
            #expect(decoded == packet)
        }
    }

    @Test func localStorePersistenceAndTruncation() {
        let suiteName = "vectorchat.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalStore(defaults: defaults)
        let id1 = store.loadOrCreateLocalPeerID()
        let id2 = store.loadOrCreateLocalPeerID()
        #expect(id1 == id2)

        var profile = UserProfile.defaultProfile(id: id1)
        profile.nickname = "Judy"
        store.saveProfile(profile)
        #expect(store.loadProfile(for: id1).nickname == "Judy")

        store.saveStealthState(true)
        #expect(store.loadStealthState() == true)

        let overLimit = (0..<(LocalStore.maxMessagesPerPeer + 25)).map { idx in
            ChatMessage(
                senderID: id1,
                recipientID: "peer-x",
                text: "msg \(idx)",
                timestamp: Date(timeIntervalSince1970: Double(idx))
            )
        }
        store.saveChatHistories(["peer-x": overLimit])
        let loaded = store.loadChatHistories()["peer-x"] ?? []
        #expect(loaded.count == LocalStore.maxMessagesPerPeer)
        #expect(loaded.last?.text == "msg \(LocalStore.maxMessagesPerPeer + 24)")
    }
}
