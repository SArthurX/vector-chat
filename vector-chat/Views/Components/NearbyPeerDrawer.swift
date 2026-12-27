import SwiftUI

struct NearbyPeerDrawer: View {
    let peers: [NearbyPeer]
    let lockedPeerID: String?
    let selectedPeerID: String?
    @Binding var isExpanded: Bool
    let onSelectPeer: (NearbyPeer) -> Void
    let onChatPeer: (NearbyPeer) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(peers.isEmpty ? HUDTheme.textSecondary.opacity(0.4) : HUDTheme.cyan)
                        .frame(width: 7, height: 7)

                    Text("附近節點 (\(peers.count))")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.textPrimary)

                    let unread = peers.reduce(0) { $0 + $1.unreadCount }
                    if unread > 0 {
                        Text("\(unread) 未讀")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(HUDTheme.background)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(HUDTheme.amber, in: Capsule())
                    }

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HUDTheme.textSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            if isExpanded {
                Divider().background(HUDTheme.borderMuted)

                if peers.isEmpty {
                    Text("尚未偵測到附近的 Vector Chat 節點")
                        .font(.system(size: 12))
                        .foregroundStyle(HUDTheme.textSecondary)
                        .padding(.vertical, 16)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(peers) { peer in
                                row(for: peer)
                            }
                        }
                        .padding(10)
                    }
                    .frame(maxHeight: 190)
                }
            }
        }
        .background(HUDTheme.surface.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(HUDTheme.borderMuted, lineWidth: 1)
        )
    }

    private func row(for peer: NearbyPeer) -> some View {
        let color = HUDTheme.accent(for: peer)
        let isFocused = peer.id == lockedPeerID || peer.id == selectedPeerID

        return HStack(spacing: 10) {
            Image(systemName: peer.isStealth ? "lock.shield.fill" : (peer.profile?.avatarSymbol ?? "iphone.radiowaves.left.and.right"))
                .font(.system(size: 16))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(peer.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(HUDTheme.textPrimary)
                        .lineLimit(1)

                    if peer.id == lockedPeerID {
                        TelemetryBadge(text: "LOCK", color: color)
                    } else if peer.isStealth {
                        TelemetryBadge(text: "STEALTH", color: HUDTheme.magenta)
                    }
                }

                HStack(spacing: 8) {
                    if let dist = peer.spatial?.distance {
                        Text(String(format: "%.2fm", dist))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(color)
                    } else {
                        Text(peer.linkState.label)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(HUDTheme.textSecondary)
                    }

                    if let az = peer.spatial?.azimuthRadians {
                        Text(String(format: "%+.0f°", SpatialMath.degrees(az)))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(HUDTheme.textSecondary)
                    }
                }
            }

            Spacer()

            if peer.canInitiateChat {
                Button {
                    onChatPeer(peer)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bubble.left.fill")
                            .font(.system(size: 11))
                        if peer.unreadCount > 0 {
                            Text("\(peer.unreadCount)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                    }
                    .foregroundStyle(HUDTheme.background)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(peer.unreadCount > 0 ? HUDTheme.amber : color, in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isFocused ? color.opacity(0.1) : HUDTheme.surfaceElevated.opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(isFocused ? color.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectPeer(peer)
        }
    }
}
