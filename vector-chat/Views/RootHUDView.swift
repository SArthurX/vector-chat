import SwiftUI

struct ChatSheetTarget: Identifiable {
    let id: String
}

struct RootHUDView: View {
    @State private var coordinator = VectorChatCoordinator()
    @State private var isDrawerExpanded = false
    @State private var showProfileEditor = false
    @State private var chatSheetTarget: ChatSheetTarget?

    var body: some View {
        ZStack {
            HUDTheme.background.ignoresSafeArea()

            VStack(spacing: 10) {
                topBar

                if let warning = coordinator.permissionWarning {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(HUDTheme.amber)
                        Text(warning)
                            .font(.system(size: 11))
                            .foregroundStyle(HUDTheme.textPrimary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(HUDTheme.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 14)
                }

                // Dual-mode primary viewport
                Group {
                    switch coordinator.hudMode {
                    case .scanner:
                        DirectionalScannerView(coordinator: coordinator)
                    case .arCamera:
                        ARCameraHUDView(coordinator: coordinator)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Active target card (locked or manually focused)
                if let activePeer = coordinator.activePeerForHUD {
                    TargetProfileCard(
                        peer: activePeer,
                        isLocked: coordinator.targeting.lockedPeerID == activePeer.id,
                        isManualSelection: coordinator.isActivePeerManualSelection,
                        onOpenChat: {
                            chatSheetTarget = ChatSheetTarget(id: activePeer.id)
                        },
                        onDismissManual: {
                            coordinator.selectPeerManually(nil)
                        }
                    )
                    .padding(.horizontal, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                NearbyPeerDrawer(
                    peers: coordinator.sortedPeers,
                    lockedPeerID: coordinator.targeting.lockedPeerID,
                    selectedPeerID: coordinator.activePeerForHUD?.id,
                    isExpanded: $isDrawerExpanded,
                    onSelectPeer: { peer in
                        coordinator.selectPeerManually(peer.id)
                    },
                    onChatPeer: { peer in
                        chatSheetTarget = ChatSheetTarget(id: peer.id)
                    }
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            }
            .animation(.easeOut(duration: 0.2), value: coordinator.activePeerForHUD?.id)

            // Incoming message HUD banner
            if let banner = coordinator.incomingBanner {
                VStack {
                    incomingBannerView(banner)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            coordinator.start()
        }
        .sheet(isPresented: $showProfileEditor) {
            ProfileEditorView(coordinator: coordinator)
        }
        .sheet(item: $chatSheetTarget) { target in
            ChatRoomView(coordinator: coordinator, peerID: target.id)
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("VECTOR CHAT")
                    .font(.system(size: 15, weight: .black, design: .monospaced))
                    .foregroundStyle(HUDTheme.cyan)
                HStack(spacing: 5) {
                    Circle()
                        .fill(coordinator.isSimulationMode ? HUDTheme.amber : HUDTheme.acid)
                        .frame(width: 6, height: 6)
                    Text(coordinator.isSimulationMode ? "SIM MODE" : "UWB LIVE")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(coordinator.isSimulationMode ? HUDTheme.amber : HUDTheme.textSecondary)
                }
            }

            Spacer()

            #if DEBUG
            if coordinator.isUWBSupported {
                Button {
                    coordinator.setSimulationMode(!coordinator.isSimulationMode)
                } label: {
                    Text(coordinator.isSimulationMode ? "實機" : "模擬")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.amber)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(HUDTheme.amber.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                }
            }
            #endif

            // Stealth toggle
            Button {
                coordinator.toggleStealth()
            } label: {
                Image(systemName: coordinator.isStealth ? "eye.slash.fill" : "eye.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(coordinator.isStealth ? HUDTheme.magenta : HUDTheme.textPrimary)
                    .frame(width: 34, height: 32)
                    .background(
                        coordinator.isStealth ? HUDTheme.magenta.opacity(0.2) : HUDTheme.surface,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(coordinator.isStealth ? HUDTheme.magenta.opacity(0.6) : HUDTheme.borderMuted, lineWidth: 1)
                    )
            }
            .accessibilityLabel(coordinator.isStealth ? "關閉隱身模式" : "開啟隱身模式")

            // Dual mode switcher (SCAN / AR)
            HStack(spacing: 2) {
                ForEach(HUDMode.allCases) { mode in
                    let isSelected = coordinator.hudMode == mode
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            coordinator.setHUDMode(mode)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: mode.systemImage)
                                .font(.system(size: 10, weight: .bold))
                            Text(mode.label)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(isSelected ? HUDTheme.background : HUDTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(isSelected ? HUDTheme.cyan : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .padding(2)
            .background(HUDTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(HUDTheme.borderMuted, lineWidth: 1)
            )

            // Profile editor button
            Button {
                showProfileEditor = true
            } label: {
                Image(systemName: coordinator.localProfile.avatarSymbol)
                    .font(.system(size: 16))
                    .foregroundStyle(Color(hex: coordinator.localProfile.accentHex))
                    .frame(width: 34, height: 32)
                    .background(HUDTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(HUDTheme.borderMuted, lineWidth: 1)
                    )
            }
            .accessibilityLabel("編輯個人名片")
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    private func incomingBannerView(_ banner: IncomingBanner) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "bubble.left.and.exclamationmark.bubble.right.fill")
                .font(.system(size: 18))
                .foregroundStyle(HUDTheme.amber)

            VStack(alignment: .leading, spacing: 2) {
                Text("新指向訊息 · \(banner.senderName)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(HUDTheme.amber)
                Text(banner.text)
                    .font(.system(size: 13))
                    .foregroundStyle(HUDTheme.textPrimary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                coordinator.dismissIncomingBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(HUDTheme.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(HUDTheme.surfaceElevated.opacity(0.96), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(HUDTheme.amber.opacity(0.7), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        .onTapGesture {
            let targetID = banner.peerID
            coordinator.dismissIncomingBanner()
            chatSheetTarget = ChatSheetTarget(id: targetID)
        }
    }
}
