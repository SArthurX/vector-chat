import Foundation
import simd

@MainActor
final class SimulationService {
    struct SimulatedTarget {
        let id: String
        let profile: UserProfile
        let isStealth: Bool
        let baseDistance: Float
        let baseAzimuthDegrees: Float
        let baseElevationDegrees: Float
        let driftPhase: Double
        let autoReplies: [String]
    }

    private let targets: [SimulatedTarget] = [
        SimulatedTarget(
            id: "sim-v",
            profile: UserProfile(
                id: "sim-v",
                nickname: "V",
                title: "網路駭客 / Netrunner",
                statusText: "正在掃描周邊節點",
                tags: ["UWB", "Swift", "Cyberware"],
                bio: "測試指向鎖定中。看到這張卡代表你已經進入我 2 公尺的掃描錐內。",
                avatarSymbol: "cpu.fill",
                accentHex: "#00F0FF",
                updatedAt: Date()
            ),
            isStealth: false,
            baseDistance: 1.8,
            baseAzimuthDegrees: -16,
            baseElevationDegrees: 2,
            driftPhase: 0.0,
            autoReplies: [
                "訊號收到了，UWB 指向鎖定很穩。",
                "純離線 P2P 延遲幾乎感受不到。",
                "試試切到 AR 義眼模式看看投影效果！"
            ]
        ),
        SimulatedTarget(
            id: "sim-judy",
            profile: UserProfile(
                id: "sim-judy",
                nickname: "Judy",
                title: "超夢技師 / BD Tuner",
                statusText: "開放指向對話",
                tags: ["AR", "Audio", "Design"],
                bio: "喜歡把空間資訊做成直覺的視覺介面，有空一起測 AR 疊加。",
                avatarSymbol: "waveform.circle.fill",
                accentHex: "#FFB800",
                updatedAt: Date()
            ),
            isStealth: false,
            baseDistance: 3.1,
            baseAzimuthDegrees: 5,
            baseElevationDegrees: -1,
            driftPhase: 1.9,
            autoReplies: [
                "嗨！你剛才從 V 切過來我這裡的時候有感覺到防抖嗎？",
                "這套暗色 HUD 的對比度在夜城很剛好。",
                "如果你把隱身打開，我這邊就只會看到加密訊號了。"
            ]
        ),
        SimulatedTarget(
            id: "sim-kira",
            profile: UserProfile(
                id: "sim-kira",
                nickname: "Kira",
                title: "匿名訊號",
                statusText: "",
                tags: [],
                bio: "",
                avatarSymbol: "shield.lefthalf.filled",
                accentHex: "#FF2E93",
                updatedAt: Date()
            ),
            isStealth: true,
            baseDistance: 4.4,
            baseAzimuthDegrees: 36,
            baseElevationDegrees: 0,
            driftPhase: 3.7,
            autoReplies: []
        )
    ]

    private var timer: Timer?
    private var startDate = Date()
    private var replyCounters: [String: Int] = [:]
    private var scheduledTasks: [Task<Void, Never>] = []

    var headingDegrees: Double = 0
    var onPeersTick: (([NearbyPeer]) -> Void)?
    var onMessageDelivered: ((_ peerID: String, _ messageID: UUID) -> Void)?
    var onSimulatedReply: ((_ message: ChatMessage) -> Void)?

    func start() {
        stop()
        startDate = Date()
        emitTick()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.emitTick()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for task in scheduledTasks {
            task.cancel()
        }
        scheduledTasks.removeAll()
    }

    func handleOutgoingMessage(_ message: ChatMessage, recipientID: String) {
        guard let target = targets.first(where: { $0.id == recipientID }) else { return }

        let ackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.onMessageDelivered?(recipientID, message.id)
        }
        scheduledTasks.append(ackTask)

        guard !target.isStealth, !target.autoReplies.isEmpty else { return }
        let replyIndex = replyCounters[recipientID, default: 0]
        replyCounters[recipientID] = replyIndex + 1
        let replyText = target.autoReplies[replyIndex % target.autoReplies.count]

        let replyTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self else { return }
            let reply = ChatMessage(
                senderID: recipientID,
                recipientID: message.senderID,
                text: replyText,
                timestamp: Date(),
                deliveryState: .delivered
            )
            self.onSimulatedReply?(reply)
        }
        scheduledTasks.append(replyTask)
    }

    private func emitTick() {
        let now = Date()
        let t = now.timeIntervalSince(startDate)
        let viewerYaw = SpatialMath.radians(Float(headingDegrees))

        let peers = targets.map { target -> NearbyPeer in
            let swayAz = Float(sin(t * 0.55 + target.driftPhase)) * 1.4
            let swayDist = Float(cos(t * 0.4 + target.driftPhase)) * 0.08
            let swayEl = Float(sin(t * 0.35 + target.driftPhase)) * 1.0

            let az = SpatialMath.radians(target.baseAzimuthDegrees + swayAz)
            let el = SpatialMath.radians(target.baseElevationDegrees + swayEl)
            let distance = max(0.5, target.baseDistance + swayDist)

            let worldDir = SIMD3<Float>(
                sin(az) * cos(el),
                sin(el),
                -cos(az) * cos(el)
            )
            let relativeDir = SpatialMath.rotateHorizontal(direction: worldDir, byYawRadians: -viewerYaw)
            let relAz = SpatialMath.azimuth(of: relativeDir)
            let relEl = SpatialMath.elevation(of: relativeDir)
            let offAxis = SpatialMath.offAxisAngle(of: relativeDir)

            let spatial = SpatialReading(
                distance: distance,
                direction: relativeDir,
                worldPosition: nil,
                azimuthRadians: relAz,
                elevationRadians: relEl,
                offAxisRadians: offAxis,
                updatedAt: now
            )

            return NearbyPeer(
                id: target.id,
                fallbackName: target.isStealth ? "隱身訊號" : target.profile.nickname,
                profile: target.isStealth ? nil : target.profile,
                isStealth: target.isStealth,
                linkState: .ranging,
                spatial: spatial,
                unreadCount: 0,
                isSimulated: true
            )
        }

        onPeersTick?(peers)
    }
}
