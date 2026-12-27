import ARKit
import SwiftUI
import simd

struct ARCameraHUDView: View {
    @Bindable var coordinator: VectorChatCoordinator
    @State private var projectedPoints: [String: CGPoint] = [:]

    private var supportsARKitCamera: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return ARWorldTrackingConfiguration.isSupported
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if supportsARKitCamera {
                    ARWorldViewContainer(
                        peers: coordinator.sortedPeers,
                        onAttachSession: { session in
                            coordinator.attachARSession(session)
                        },
                        onProjectedPoints: { points in
                            projectedPoints = points
                        }
                    )
                    .ignoresSafeArea(edges: .horizontal)
                } else {
                    SimulatedARBackdrop()
                        .onAppear {
                            projectedPoints = fallbackPoints(in: geo.size)
                        }
                        .onChange(of: coordinator.sortedPeers) { _, _ in
                            projectedPoints = fallbackPoints(in: geo.size)
                        }
                        .onChange(of: geo.size) { _, newSize in
                            projectedPoints = fallbackPoints(in: newSize)
                        }
                }

                // Floating HUD badges anchored to projected target positions
                ForEach(coordinator.sortedPeers) { peer in
                    if let point = projectedPoints[peer.id] {
                        let isLocked = coordinator.targeting.lockedPeerID == peer.id
                        let isSelected = coordinator.activePeerForHUD?.id == peer.id
                        ARPeerTagView(peer: peer, isLocked: isLocked, isSelected: isSelected)
                            .position(clamped(point, inside: geo.size))
                            .onTapGesture {
                                coordinator.selectPeerManually(peer.id)
                            }
                            .animation(.easeOut(duration: 0.08), value: point)
                    }
                }

                // Central Kiroshi-style optical reticle
                ZStack {
                    CornerBrackets(cornerLength: 16)
                        .stroke(reticleColor.opacity(0.85), lineWidth: 1.5)
                        .frame(width: 112, height: 112)

                    Circle()
                        .stroke(reticleColor.opacity(0.28), lineWidth: 1.2)
                        .frame(width: 44, height: 44)

                    Circle()
                        .trim(from: 0, to: coordinator.targeting.lockProgress)
                        .stroke(reticleColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: 44, height: 44)
                        .rotationEffect(.degrees(-90))

                    Circle()
                        .fill(reticleColor)
                        .frame(width: 4, height: 4)
                }
                .allowsHitTesting(false)

                // Top status strip inside AR viewport
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        TelemetryBadge(
                            text: supportsARKitCamera ? "AR OPTIC LINK" : "AR 模擬視場",
                            color: supportsARKitCamera ? HUDTheme.cyan : HUDTheme.amber
                        )
                        TelemetryBadge(
                            text: String(format: "傾角 %.0f°", coordinator.currentPitchDegrees),
                            color: HUDTheme.textSecondary
                        )
                        Spacer()
                        TelemetryBadge(
                            text: convergenceBadgeText,
                            color: convergenceBadgeColor
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    if let hint = coordinator.activeConvergenceHint {
                        HStack(spacing: 8) {
                            Image(systemName: "viewfinder.circle")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(HUDTheme.amber)
                            Text(hint)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(HUDTheme.textPrimary)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            if coordinator.isSimulationMode {
                                Button("完成校準") {
                                    coordinator.triggerSimulatedARCalibration()
                                }
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(HUDTheme.background)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(HUDTheme.amber, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(HUDTheme.background.opacity(0.84), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(HUDTheme.amber.opacity(0.55), lineWidth: 1)
                        )
                        .padding(.horizontal, 16)
                    }

                    Spacer()

                    if coordinator.isSimulationMode {
                        SimulationHeadingControl(
                            headingDegrees: $coordinator.simulatedHeadingDegrees,
                            pitchDegrees: $coordinator.simulatedPitchDegrees,
                            isTiltCompensationEnabled: $coordinator.isTiltCompensationEnabled
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(HUDTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 12)
        }
        .onDisappear {
            coordinator.attachARSession(nil)
        }
    }

    private var reticleColor: Color {
        if coordinator.isStealth { return HUDTheme.magenta }
        if let lockedID = coordinator.targeting.lockedPeerID,
           let peer = coordinator.peers[lockedID] {
            return HUDTheme.accent(for: peer)
        }
        return HUDTheme.cyan
    }

    private var convergenceBadgeText: String {
        if coordinator.targeting.lockedPeerID != nil && coordinator.isARConverged {
            return "LOCKED"
        }
        if coordinator.isARConverged {
            return "AR CONVERGED"
        }
        if coordinator.activeConvergenceHint != nil {
            return "CALIBRATING"
        }
        return coordinator.targeting.lockedPeerID != nil ? "LOCKED" : "TRACKING"
    }

    private var convergenceBadgeColor: Color {
        if coordinator.isARConverged {
            return coordinator.targeting.lockedPeerID != nil ? reticleColor : HUDTheme.acid
        }
        if coordinator.activeConvergenceHint != nil {
            return HUDTheme.amber
        }
        return reticleColor
    }

    private func fallbackPoints(in size: CGSize) -> [String: CGPoint] {
        var result: [String: CGPoint] = [:]
        for peer in coordinator.sortedPeers {
            guard let spatial = peer.spatial,
                  let dir = spatial.rawDirection ?? spatial.direction else { continue }
            let az = SpatialMath.azimuth(of: dir)
            let el = SpatialMath.elevation(of: dir)
            if let point = SpatialMath.fallbackViewportPoint(
                azimuth: az,
                elevation: el,
                viewportSize: size
            ) {
                result[peer.id] = point
            }
        }
        return result
    }

    private func clamped(_ point: CGPoint, inside size: CGSize) -> CGPoint {
        let padX: CGFloat = 68
        let padY: CGFloat = 58
        return CGPoint(
            x: max(padX, min(size.width - padX, point.x)),
            y: max(padY, min(size.height - padY, point.y))
        )
    }
}

private struct ARPeerTagView: View {
    let peer: NearbyPeer
    let isLocked: Bool
    let isSelected: Bool

    var body: some View {
        let color = HUDTheme.accent(for: peer)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: peer.isStealth ? "lock.shield.fill" : (peer.profile?.avatarSymbol ?? "dot.radiowaves.left.and.right"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color)

                Text(peer.displayTitle)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(HUDTheme.textPrimary)
                    .lineLimit(1)

                if peer.unreadCount > 0 {
                    Text("\(peer.unreadCount)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.background)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(HUDTheme.amber, in: Capsule())
                }
            }

            HStack(spacing: 6) {
                if let dist = peer.spatial?.distance {
                    Text(String(format: "%.2fm", dist))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(color)
                }
                Text(peer.isStealth ? "ENCRYPTED" : (isLocked ? "LOCKED" : "IN SIGHT"))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(HUDTheme.textSecondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(HUDTheme.background.opacity(isLocked || isSelected ? 0.88 : 0.72), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            CornerBrackets(cornerLength: 9)
                .stroke(color.opacity(isLocked || isSelected ? 0.95 : 0.55), lineWidth: isLocked ? 1.6 : 1)
        )
        .shadow(color: color.opacity(isLocked ? 0.45 : 0.15), radius: isLocked ? 10 : 4)
    }
}

private struct SimulatedARBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hex: "#09111E"),
                    Color(hex: "#0C1829"),
                    Color(hex: "#070B12")
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Perspective grid lines
            Canvas { context, size in
                let horizonY = size.height * 0.46
                var gridPath = Path()

                for i in -6...6 {
                    let bottomX = size.width * 0.5 + CGFloat(i) * (size.width * 0.18)
                    let topX = size.width * 0.5 + CGFloat(i) * 18
                    gridPath.move(to: CGPoint(x: topX, y: horizonY))
                    gridPath.addLine(to: CGPoint(x: bottomX, y: size.height))
                }

                for row in 0...7 {
                    let t = pow(CGFloat(row) / 7.0, 1.7)
                    let y = horizonY + t * (size.height - horizonY)
                    gridPath.move(to: CGPoint(x: 0, y: y))
                    gridPath.addLine(to: CGPoint(x: size.width, y: y))
                }

                context.stroke(gridPath, with: .color(HUDTheme.cyan.opacity(0.14)), lineWidth: 0.75)

                var horizonPath = Path()
                horizonPath.move(to: CGPoint(x: 0, y: horizonY))
                horizonPath.addLine(to: CGPoint(x: size.width, y: horizonY))
                context.stroke(horizonPath, with: .color(HUDTheme.cyan.opacity(0.3)), lineWidth: 1)
            }
        }
    }
}

private struct ARWorldViewContainer: UIViewRepresentable {
    let peers: [NearbyPeer]
    let onAttachSession: (ARSession?) -> Void
    let onProjectedPoints: ([String: CGPoint]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onProjectedPoints: onProjectedPoints)
    }

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.automaticallyUpdatesLighting = true
        view.session.delegate = context.coordinator
        context.coordinator.view = view

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = []
        view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        onAttachSession(view.session)
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {
        context.coordinator.peers = peers
        context.coordinator.onProjectedPoints = onProjectedPoints
    }

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: Coordinator) {
        uiView.session.pause()
        uiView.session.delegate = nil
    }

    final class Coordinator: NSObject, ARSessionDelegate {
        weak var view: ARSCNView?
        var peers: [NearbyPeer] = []
        var onProjectedPoints: ([String: CGPoint]) -> Void
        private var lastEmitTime: CFTimeInterval = 0

        init(onProjectedPoints: @escaping ([String: CGPoint]) -> Void) {
            self.onProjectedPoints = onProjectedPoints
        }

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            let now = CACurrentMediaTime()
            guard now - lastEmitTime >= 1.0 / 30.0 else { return }
            lastEmitTime = now

            guard let view else { return }
            let size = view.bounds.size
            guard size.width > 0, size.height > 0 else { return }

            let cameraTransformInv = simd_inverse(frame.camera.transform)
            var projected: [String: CGPoint] = [:]

            for peer in peers {
                guard let spatial = peer.spatial else { continue }
                if let worldPos = spatial.worldPosition {
                    let camSpace = cameraTransformInv * SIMD4<Float>(worldPos.x, worldPos.y, worldPos.z, 1)
                    if camSpace.z < -0.1 {
                        let screenPoint = view.projectPoint(SCNVector3(worldPos.x, worldPos.y, worldPos.z))
                        if screenPoint.z >= 0 && screenPoint.z <= 1 {
                            projected[peer.id] = CGPoint(x: CGFloat(screenPoint.x), y: CGFloat(screenPoint.y))
                            continue
                        }
                    }
                }

                if let dir = spatial.rawDirection ?? spatial.direction {
                    let az = SpatialMath.azimuth(of: dir)
                    let el = SpatialMath.elevation(of: dir)
                    if let fallback = SpatialMath.fallbackViewportPoint(azimuth: az, elevation: el, viewportSize: size) {
                        projected[peer.id] = fallback
                    }
                }
            }

            Task { @MainActor [onProjectedPoints] in
                onProjectedPoints(projected)
            }
        }
    }
}
