import SwiftUI

struct ProfileEditorView: View {
    @Bindable var coordinator: VectorChatCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var draftProfile: UserProfile
    @State private var tagsInput: String

    init(coordinator: VectorChatCoordinator) {
        self.coordinator = coordinator
        _draftProfile = State(initialValue: coordinator.localProfile)
        _tagsInput = State(initialValue: coordinator.localProfile.tags.joined(separator: ", "))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名片預覽") {
                    previewCard
                        .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                        .listRowBackground(Color.clear)
                }

                Section("隱私控制") {
                    Toggle(isOn: Binding(
                        get: { coordinator.isStealth },
                        set: { newValue in
                            if newValue != coordinator.isStealth {
                                coordinator.toggleStealth()
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("隱身模式")
                                .foregroundStyle(HUDTheme.textPrimary)
                            Text("開啟時於協定層停止廣播個人名片，對方僅見加密訊號。")
                                .font(.caption)
                                .foregroundStyle(HUDTheme.textSecondary)
                        }
                    }
                    .tint(HUDTheme.magenta)
                }

                Section("公開資訊") {
                    TextField("暱稱", text: $draftProfile.nickname)
                    TextField("頭銜 / 身分", text: $draftProfile.title)
                    TextField("目前狀態", text: $draftProfile.statusText)
                    TextField("標籤（逗號分隔，最多 3 個）", text: $tagsInput)
                    TextField("簡介", text: $draftProfile.bio, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section("頭像符號") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ForEach(UserProfile.avatarPresets, id: \.self) { symbol in
                            let selected = draftProfile.avatarSymbol == symbol
                            let color = Color(hex: draftProfile.accentHex)
                            Button {
                                draftProfile.avatarSymbol = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 24))
                                    .foregroundStyle(selected ? color : HUDTheme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(selected ? color.opacity(0.18) : HUDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(selected ? color : Color.clear, lineWidth: 1.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("霓虹強調色") {
                    HStack(spacing: 14) {
                        ForEach(UserProfile.accentPresets, id: \.self) { hex in
                            let color = Color(hex: hex)
                            let selected = draftProfile.accentHex == hex
                            Button {
                                draftProfile.accentHex = hex
                            } label: {
                                Circle()
                                    .fill(color)
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white, lineWidth: selected ? 2.5 : 0)
                                            .padding(-3)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HUDTheme.background.ignoresSafeArea())
            .navigationTitle("我的名片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                    .foregroundStyle(HUDTheme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") {
                        draftProfile.tags = parsedTags
                        coordinator.updateProfile(draftProfile)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(HUDTheme.cyan)
                }
            }
        }
    }

    private var parsedTags: [String] {
        tagsInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(UserProfile.maxTagCount)
            .map { String($0) }
    }

    private var previewCard: some View {
        let previewPeer = NearbyPeer(
            id: coordinator.localPeerID,
            fallbackName: draftProfile.nickname,
            profile: {
                var p = draftProfile
                p.tags = parsedTags
                return p
            }(),
            isStealth: coordinator.isStealth,
            linkState: .ranging,
            spatial: SpatialReading(distance: 1.5, direction: SIMD3<Float>(0, 0, -1), updatedAt: Date())
        )

        return TargetProfileCard(
            peer: previewPeer,
            isLocked: true,
            isManualSelection: false,
            onOpenChat: {},
            onDismissManual: {}
        )
    }
}
