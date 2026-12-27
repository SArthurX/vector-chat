import SwiftUI

struct DirectionalScannerView: View {
    @Bindable var coordinator: VectorChatCoordinator

    private let maxRadarRange: Float = 8.0
    private let acquireHalfAngle: Double = 18.0

    var body: some View {
        VStack(spacing: 12) {
            CompassStripView(
                peers: coordinator.sortedPeers,
                lockedPeerID: coordinator.targeting.lockedPeerID,
                candidatePeerID: coordinator.targeting.candidatePeerID
            )
            .padding(.horizontal, 16)

            // Posture / tilt compensation telemetry pill
            HStack(spacing: 8) {
                TelemetryBadge(
                    text: String(format: "傾角 %.0f°", coordinator.currentPitchDegrees),
                    color: HUDTheme.textSecondary
                )
                TelemetryBadge(
                    text: coordinator.isTiltCompensationEnabled ? "水平補償 ON" : "RAW 原始向量",
                    color: coordinator.isTiltCompensationEnabled ? HUDTheme.acid : HUDTheme.amber
                )
                Spacer()
                TelemetryBadge(text: "MODE: HORIZONTAL", color: HUDTheme.cyan)
            }
            .padding(.horizontal, 16)

            GeometryReader { geo in
                let side = min(geo.size.width - 24, geo.size.height - 8, 330)
                let radius = max(80, side / 2)
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

                ZStack {
                    // Ambient radial glow
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [HUDTheme.cyan.opacity(0.10), .clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: radius * 1.1
                            )
                        )
                        .frame(width: radius * 2.2, height: radius * 2.2)
                        .position(center)

                    // Forward pointing cone (±18°)
                    ScanConeShape(halfAngleDegrees: acquireHalfAngle)
                        .fill(
                            LinearGradient(
                                colors: [coneColor.opacity(0.24), coneColor.opacity(0.03)],
                                startPoint: .center,
                                endPoint: .top
                            )
                        )
                        .frame(width: radius * 2, height: radius * 2)
                        .position(center)

                    ScanConeShape(halfAngleDegrees: acquireHalfAngle)
                        .stroke(coneColor.opacity(coordinator.targeting.lockedPeerID != nil ? 0.8 : 0.38), lineWidth: 1.2)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(center)

                    // Range rings: 2m / 4m / 6m / 8m
                    ForEach([2, 4, 6, 8], id: \.self) { meters in
                        let fraction = CGFloat(meters) / CGFloat(maxRadarRange)
                        let diameter = radius * 2 * fraction
                        Circle()
                            .stroke(
                                meters == 8 ? HUDTheme.cyan.opacity(0.45) : HUDTheme.cyan.opacity(0.18),
                                style: StrokeStyle(lineWidth: meters == 8 ? 1.2 : 0.75, dash: meters == 8 ? [] : [4, 4])
                            )
                            .frame(width: diameter, height: diameter)
                            .position(center)

                        Text("\(meters)m")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(HUDTheme.textSecondary.opacity(0.7))
                            .position(x: center.x + diameter / 2 - 14, y: center.y + 10)
                    }

                    // Crosshair axes
                    Path { path in
                        path.move(to: CGPoint(x: center.x - radius, y: center.y))
                        path.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                        path.move(to: CGPoint(x: center.x, y: center.y - radius))
                        path.addLine(to: CGPoint(x: center.x, y: center.y + radius))
                    }
                    .stroke(HUDTheme.cyan.opacity(0.16), lineWidth: 0.75)

                    // Peer blips
                    ForEach(coordinator.sortedPeers) { peer in
                        if let spatial = peer.spatial,
                           let dir = spatial.direction,
                           let dist = spatial.distance {
                            let offset = SpatialMath.radarOffset(
                                distance: dist,
                                direction: dir,
                                maxRange: maxRadarRange,
                                radarRadius: radius - 14
                            )
                            let isLocked = coordinator.targeting.lockedPeerID == peer.id
                            let isSelected = coordinator.activePeerForHUD?.id == peer.id
                            let isCandidate = coordinator.targeting.candidatePeerID == peer.id

                            RadarBlipView(
                                peer: peer,
                                distance: dist,
                                isLocked: isLocked,
                                isSelected: isSelected,
                                isCandidate: isCandidate
                            )
                            .position(x: center.x + offset.x, y: center.y + offset.y)
                            .onTapGesture {
                                if coordinator.manualSelectedPeerID == peer.id {
                                    coordinator.selectPeerManually(nil)
                                } else {
                                    coordinator.selectPeerManually(peer.id)
                                }
                            }
                            .animation(.easeOut(duration: 0.14), value: offset)
                        }
                    }

                    // Center reticle & lock progress ring
                    ZStack {
                        Circle()
                            .stroke(HUDTheme.cyan.opacity(0.25), lineWidth: 2)
                            .frame(width: 48, height: 48)

                        Circle()
                            .trim(from: 0, to: coordinator.targeting.lockProgress)
                            .stroke(coneColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .frame(width: 48, height: 48)
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.1), value: coordinator.targeting.lockProgress)

                        Circle()
                            .fill(coordinator.isStealth ? HUDTheme.magenta : HUDTheme.cyan)
                            .frame(width: 8, height: 8)
                            .shadow(color: (coordinator.isStealth ? HUDTheme.magenta : HUDTheme.cyan).opacity(0.8), radius: 6)
                    }
                    .position(center)

                    // Status readout under reticle
                    Text(statusText)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(HUDTheme.background.opacity(0.82), in: Capsule())
                        .position(x: center.x, y: center.y + 40)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    coordinator.selectPeerManually(nil)
                }
            }

            if coordinator.isSimulationMode {
                SimulationHeadingControl(
                    headingDegrees: $coordinator.simulatedHeadingDegrees,
                    pitchDegrees: $coordinator.simulatedPitchDegrees,
                    isTiltCompensationEnabled: $coordinator.isTiltCompensationEnabled
                )
                .padding(.horizontal, 16)
            }
        }
    }

    private var coneColor: Color {
        if let lockedID = coordinator.targeting.lockedPeerID,
           let lockedPeer = coordinator.peers[lockedID] {
            return HUDTheme.accent(for: lockedPeer)
        }
        return HUDTheme.cyan
    }

    private var statusText: String {
        if coordinator.isStealth {
            return "STEALTH ACTIVE"
        }
        if coordinator.targeting.lockedPeerID != nil {
            return "TARGET LOCKED"
        }
        if coordinator.targeting.candidatePeerID != nil {
            return "ACQUIRING..."
        }
        return "SCANNING"
    }

    private var statusColor: Color {
        if coordinator.isStealth { return HUDTheme.magenta }
        if coordinator.targeting.lockedPeerID != nil { return coneColor }
        return HUDTheme.cyan.opacity(0.85)
    }
}

private struct CompassStripView: View {
    let peers: [NearbyPeer]
    let lockedPeerID: String?
    let candidatePeerID: String?

    private let halfSpanDegrees: Float = 60

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(HUDTheme.surface.opacity(0.85))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(HUDTheme.border, lineWidth: 0.75)
                    )

                // Degree ticks
                ForEach([-45, -30, -15, 0, 15, 30, 45], id: \.self) { deg in
                    let norm = CGFloat(Float(deg) / halfSpanDegrees)
                    let x = width * (0.5 + norm * 0.45)
                    VStack(spacing: 2) {
                        Rectangle()
                            .fill(deg == 0 ? HUDTheme.cyan : HUDTheme.textSecondary.opacity(0.35))
                            .frame(width: deg == 0 ? 1.5 : 1, height: deg == 0 ? 10 : 6)
                        Text(deg == 0 ? "0°" : "\(deg > 0 ? "+" : "")\(deg)°")
                            .font(.system(size: 8, weight: .medium, design: .monospaced))
                            .foregroundStyle(deg == 0 ? HUDTheme.cyan : HUDTheme.textSecondary.opacity(0.75))
                    }
                    .position(x: x, y: geo.size.height / 2 + 2)
                }

                // Target azimuth markers
                ForEach(peers) { peer in
                    if let az = peer.spatial?.azimuthRadians {
                        let deg = SpatialMath.degrees(az)
                        let clamped = max(-halfSpanDegrees, min(halfSpanDegrees, deg))
                        let x = width * (0.5 + CGFloat(clamped / halfSpanDegrees) * 0.45)
                        let isHighlighted = peer.id == lockedPeerID || peer.id == candidatePeerID
                        let color = HUDTheme.accent(for: peer)

                        VStack(spacing: 1) {
                            Image(systemName: "arrowtriangle.down.fill")
                                .font(.system(size: isHighlighted ? 9 : 7))
                                .foregroundStyle(color)
                            Text(peer.shortLabel)
                                .font(.system(size: 7, weight: .bold, design: .monospaced))
                                .foregroundStyle(color)
                        }
                        .position(x: x, y: 11)
                    }
                }
            }
        }
        .frame(height: 36)
    }
}

private struct RadarBlipView: View {
    let peer: NearbyPeer
    let distance: Float
    let isLocked: Bool
    let isSelected: Bool
    let isCandidate: Bool

    var body: some View {
        let color = HUDTheme.accent(for: peer)
        VStack(spacing: 3) {
            ZStack {
                if isLocked || isSelected || isCandidate {
                    Circle()
                        .stroke(color.opacity(isLocked ? 0.9 : 0.55), style: StrokeStyle(lineWidth: isLocked ? 2 : 1, dash: peer.isStealth ? [3, 2] : []))
                        .frame(width: isLocked ? 30 : 24, height: isLocked ? 30 : 24)
                }

                Circle()
                    .fill(color.opacity(peer.isStealth ? 0.3 : 0.9))
                    .frame(width: isLocked ? 14 : 11, height: isLocked ? 14 : 11)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.85), lineWidth: 1)
                    )
                    .shadow(color: color.opacity(0.8), radius: isLocked ? 8 : 4)

                if peer.unreadCount > 0 {
                    Circle()
                        .fill(HUDTheme.amber)
                        .frame(width: 8, height: 8)
                        .offset(x: 9, y: -9)
                }
            }

            Text("\(peer.shortLabel) \(String(format: "%.1fm", distance))")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(HUDTheme.background.opacity(0.8), in: RoundedRectangle(cornerRadius: 3))
        }
    }
}

struct SimulationHeadingControl: View {
    @Binding var headingDegrees: Double
    @Binding var pitchDegrees: Double
    @Binding var isTiltCompensationEnabled: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Label("模擬姿態", systemImage: "gyroscope")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(HUDTheme.amber)
                Spacer()
                Button {
                    isTiltCompensationEnabled.toggle()
                } label: {
                    Text(isTiltCompensationEnabled ? "補償 ON" : "補償 OFF")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(isTiltCompensationEnabled ? HUDTheme.background : HUDTheme.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            isTiltCompensationEnabled ? HUDTheme.acid : HUDTheme.amber.opacity(0.18),
                            in: Capsule()
                        )
                }
                Button("歸零") {
                    withAnimation(.easeOut(duration: 0.2)) {
                        headingDegrees = 0
                        pitchDegrees = 35
                    }
                }
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(HUDTheme.cyan)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(HUDTheme.cyan.opacity(0.14), in: Capsule())
            }

            HStack(spacing: 8) {
                Text("水平")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(HUDTheme.textSecondary)
                    .frame(width: 28, alignment: .leading)
                Slider(value: $headingDegrees, in: -90...90, step: 1)
                    .tint(HUDTheme.amber)
                Text(String(format: "%+.0f°", headingDegrees))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(HUDTheme.textPrimary)
                    .frame(width: 36, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Text("傾角")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(HUDTheme.textSecondary)
                    .frame(width: 28, alignment: .leading)
                Slider(value: $pitchDegrees, in: 0...75, step: 1)
                    .tint(HUDTheme.cyan)
                Text(String(format: "%.0f°", pitchDegrees))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(HUDTheme.textPrimary)
                    .frame(width: 36, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HUDTheme.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(HUDTheme.amber.opacity(0.35), lineWidth: 0.75)
        )
    }
}
