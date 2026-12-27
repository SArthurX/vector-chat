import SwiftUI

struct ChatRoomView: View {
    @Bindable var coordinator: VectorChatCoordinator
    let peerID: String
    @Environment(\.dismiss) private var dismiss

    @State private var draft = ""
    @State private var showingClearConfirm = false

    private var peer: NearbyPeer? {
        coordinator.peers[peerID]
    }

    private var messages: [ChatMessage] {
        coordinator.messages(for: peerID)
    }

    private var accentColor: Color {
        guard let peer else { return HUDTheme.cyan }
        return HUDTheme.accent(for: peer)
    }

    private var canSend: Bool {
        guard let peer else { return false }
        return peer.canInitiateChat
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                telemetryBar

                if let peer, peer.isStealth {
                    offlineBanner("對方已開啟隱身模式，暫停發送新訊息。")
                } else if peer == nil || peer?.linkState == .disconnected {
                    offlineBanner("對方已離開近場範圍或斷線，連線恢復後即可繼續傳送。")
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if messages.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "waveform.path.ecg")
                                        .font(.system(size: 28))
                                        .foregroundStyle(accentColor.opacity(0.6))
                                    Text("加密 P2P 頻道已就緒")
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(HUDTheme.textSecondary)
                                    Text("訊息透過本地 MultipeerConnectivity 直接傳輸，不經任何伺服器。")
                                        .font(.system(size: 11))
                                        .foregroundStyle(HUDTheme.textSecondary.opacity(0.75))
                                        .multilineTextAlignment(.center)
                                }
                                .padding(.top, 48)
                                .padding(.horizontal, 28)
                            }

                            ForEach(messages) { message in
                                ChatBubbleRow(
                                    message: message,
                                    isMine: message.senderID == coordinator.localPeerID,
                                    accentColor: accentColor
                                )
                                .id(message.id)
                            }
                        }
                        .padding(14)
                    }
                    .onChange(of: messages.count) { _, _ in
                        if let lastID = messages.last?.id {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(lastID, anchor: .bottom)
                            }
                        }
                    }
                }

                inputBar
            }
            .background(HUDTheme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("關閉") {
                        dismiss()
                    }
                    .foregroundStyle(HUDTheme.cyan)
                }
                ToolbarItem(placement: .principal) {
                    Text(peer?.displayTitle ?? "離線節點")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.textPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(HUDTheme.textSecondary)
                    }
                    .disabled(messages.isEmpty)
                }
            }
            .confirmationDialog("確定清除與此節點的本地對話紀錄？", isPresented: $showingClearConfirm, titleVisibility: .visible) {
                Button("清除紀錄", role: .destructive) {
                    coordinator.clearChat(for: peerID)
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear {
                coordinator.openChat(with: peerID)
            }
            .onDisappear {
                coordinator.closeChat()
            }
        }
    }

    private var telemetryBar: some View {
        HStack(spacing: 10) {
            if let spatial = peer?.spatial, let dist = spatial.distance {
                Label(String(format: "%.2f m", dist), systemImage: "ruler")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(accentColor)

                if let az = spatial.azimuthRadians {
                    let deg = SpatialMath.degrees(az)
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(Double(deg)))
                        Text(String(format: "%+.0f°", deg))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(HUDTheme.textPrimary)
                }
            } else {
                Text("無即時 UWB 讀值")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(HUDTheme.textSecondary)
            }

            Spacer()

            TelemetryBadge(
                text: peer?.isSimulated == true ? "SIM LINK" : (peer?.linkState.label ?? "OFFLINE"),
                color: peer?.isSimulated == true ? HUDTheme.amber : accentColor
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(HUDTheme.surface)
        .overlay(alignment: .bottom) {
            Divider().background(HUDTheme.border)
        }
    }

    private func offlineBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(HUDTheme.amber)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(HUDTheme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(HUDTheme.amber.opacity(0.16))
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField(canSend ? "輸入指向訊息..." : "目前無法發送訊息", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(HUDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(HUDTheme.borderMuted, lineWidth: 1)
                )
                .foregroundStyle(HUDTheme.textPrimary)
                .disabled(!canSend)
                .submitLabel(.send)
                .onSubmit(sendDraft)

            Button(action: sendDraft) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(HUDTheme.background)
                    .frame(width: 40, height: 40)
                    .background(canSend && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? accentColor : HUDTheme.textSecondary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
            }
            .disabled(!canSend || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(HUDTheme.surface)
        .overlay(alignment: .top) {
            Divider().background(HUDTheme.borderMuted)
        }
    }

    private func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, canSend else { return }
        coordinator.sendMessage(text, to: peerID)
        draft = ""
    }
}

private struct ChatBubbleRow: View {
    let message: ChatMessage
    let isMine: Bool
    let accentColor: Color

    var body: some View {
        HStack {
            if isMine { Spacer(minLength: 44) }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 14))
                    .foregroundStyle(isMine ? HUDTheme.background : HUDTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        isMine ? accentColor : HUDTheme.surfaceElevated,
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(isMine ? Color.clear : HUDTheme.borderMuted, lineWidth: 1)
                    )

                HStack(spacing: 4) {
                    Text(message.timestamp, style: .time)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(HUDTheme.textSecondary.opacity(0.8))

                    if isMine {
                        switch message.deliveryState {
                        case .sending:
                            Text("傳送中")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(HUDTheme.textSecondary)
                        case .delivered:
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(accentColor)
                        case .failed:
                            Text("失敗")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(HUDTheme.magenta)
                        }
                    }
                }
            }

            if !isMine { Spacer(minLength: 44) }
        }
    }
}
