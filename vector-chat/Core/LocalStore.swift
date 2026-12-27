import Foundation

final class LocalStore {
    static let maxMessagesPerPeer = 200

    private enum Keys {
        static let localPeerID = "vectorchat.v2.localPeerID"
        static let localProfile = "vectorchat.v2.localProfile"
        static let isStealth = "vectorchat.v2.isStealth"
        static let chatHistories = "vectorchat.v2.chatHistories"
    }

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func loadOrCreateLocalPeerID() -> String {
        if let existing = defaults.string(forKey: Keys.localPeerID), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: Keys.localPeerID)
        return generated
    }

    func loadProfile(for localPeerID: String) -> UserProfile {
        guard let data = defaults.data(forKey: Keys.localProfile),
              let profile = try? decoder.decode(UserProfile.self, from: data) else {
            let fallback = UserProfile.defaultProfile(id: localPeerID)
            saveProfile(fallback)
            return fallback
        }
        return profile
    }

    func saveProfile(_ profile: UserProfile) {
        guard let data = try? encoder.encode(profile) else { return }
        defaults.set(data, forKey: Keys.localProfile)
    }

    func loadStealthState() -> Bool {
        defaults.bool(forKey: Keys.isStealth)
    }

    func saveStealthState(_ isStealth: Bool) {
        defaults.set(isStealth, forKey: Keys.isStealth)
    }

    func loadChatHistories() -> [String: [ChatMessage]] {
        guard let data = defaults.data(forKey: Keys.chatHistories),
              let histories = try? decoder.decode([String: [ChatMessage]].self, from: data) else {
            return [:]
        }
        return histories
    }

    func saveChatHistories(_ histories: [String: [ChatMessage]]) {
        let trimmed = histories.mapValues { messages in
            messages.count > Self.maxMessagesPerPeer
                ? Array(messages.suffix(Self.maxMessagesPerPeer))
                : messages
        }
        guard let data = try? encoder.encode(trimmed) else { return }
        defaults.set(data, forKey: Keys.chatHistories)
    }

    func clearHistory(for peerID: String) {
        var histories = loadChatHistories()
        histories.removeValue(forKey: peerID)
        saveChatHistories(histories)
    }
}
