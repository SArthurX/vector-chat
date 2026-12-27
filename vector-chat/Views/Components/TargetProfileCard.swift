import SwiftUI

struct TargetProfileCard: View {
    let peer: NearbyPeer
    let isLocked: Bool
    let isManualSelection: Bool
    let onOpenChat: () -> Void
    let onDismissManual: () -> Void

    var body: some View {
        let color = HUDTheme.accent(for: peer)

        VStack(alignment: .leading, spacing: 10) {
            // Telemetry header
            HStack(spacing: 8) {
                TelemetryBadge(text: statusBadgeText, color: color)

                if let dist = peer.spatial?.distance {
                    Text(String(format: "%.2f m", dist))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.textPrimary)
                }

                if let az = peer.spatial?.azimuthRadians {
                    Text(String(format: "%+.0f°", SpatialMath.degrees(az)))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(HUDTheme.textSecondary)
                }

                if peer.isSimulated {
                    TelemetryBadge(text: "SIM", color: HUDTheme.amber)
                }

                Spacer()

                if isManualSelection {
                    Button(action: onDismissManual) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(HUDTheme.textSecondary)
                    }
                }
            }

            if peer.isStealth {
                stealthBody(color: color)
            } else {
                publicBody(color: color)
            }
        }
        .padding(14)
        .background(HUDTheme.surface.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(color.opacity(0.45), lineWidth: 1)
        )
        .overlay(
            CornerBrackets(cornerLength: 14)
                .stroke(color.opacity(0.95), lineWidth: 1.5)
        )
        .shadow(color: color.opacity(0.2), radius: 14, y: 4)
    }

    private var statusBadgeText: String {
        if peer.isStealth { return "SIGNAL ENCRYPTED" }
        if isLocked { return "UWB LOCKED" }
        if isManualSelection { return "MANUAL FOCUS" }
        return peer.linkState.label
    }

    @ViewBuilder
    private func stealthBody(color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 28))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text("隱身訊號")
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
                Text("對方已開啟隱身模式，未廣播個人名片且停用新對話。")
                    .font(.system(size: 12))
                    .foregroundStyle(HUDTheme.textSecondary)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private func publicBody(color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: peer.profile?.avatarSymbol ?? "person.crop.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(color.opacity(0.4), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(peer.displayTitle)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(HUDTheme.textPrimary)
                        .lineLimit(1)

                    if let title = peer.profile?.title, !title.isEmpty {
                        Text(title)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(color)
                            .lineLimit(1)
                    }
                }

                if let status = peer.profile?.statusText, !status.isEmpty {
                    Text(status)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(HUDTheme.textSecondary)
                        .lineLimit(1)
                }

                if let tags = peer.profile?.tags, !tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)
        }

        if let bio = peer.profile?.bio, !bio.isEmpty {
            Text(bio)
                .font(.system(size: 12))
                .foregroundStyle(HUDTheme.textPrimary.opacity(0.85))
                .lineLimit(2)
        }

        Button(action: onOpenChat) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                Text("開啟指向通訊")
                    .font(.system(size: 14, weight: .bold))
                if peer.unreadCount > 0 {
                    Text("\(peer.unreadCount)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.background)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(HUDTheme.amber, in: Capsule())
                }
            }
            .foregroundStyle(HUDTheme.background)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(peer.canInitiateChat ? color : HUDTheme.textSecondary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        }
        .disabled(!peer.canInitiateChat)
    }
}
