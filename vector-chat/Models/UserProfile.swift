import Foundation
import UIKit

struct UserProfile: Codable, Equatable, Sendable {
    let id: String
    var nickname: String
    var title: String
    var statusText: String
    var tags: [String]
    var bio: String
    var avatarSymbol: String
    var accentHex: String
    var updatedAt: Date

    static let maxTagCount = 3

    static let avatarPresets: [String] = [
        "person.crop.circle.fill",
        "cpu.fill",
        "bolt.circle.fill",
        "waveform.circle.fill",
        "eye.circle.fill",
        "antenna.radiowaves.left.and.right.circle.fill",
        "shield.lefthalf.filled",
        "sparkles"
    ]

    static let accentPresets: [String] = [
        "#00F0FF", // Cyber Cyan
        "#FFB800", // Signal Amber
        "#FF2E93", // Neon Magenta
        "#39FF14"  // Acid Green
    ]

    static func defaultProfile(id: String) -> UserProfile {
        let deviceName = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let nickname = deviceName.isEmpty ? "Runner" : String(deviceName.prefix(20))
        return UserProfile(
            id: id,
            nickname: nickname,
            title: "近場通訊節點",
            statusText: "開放指向交流",
            tags: ["UWB", "P2P"],
            bio: "用 Vector Chat 朝我掃描即可開啟對話。",
            avatarSymbol: "antenna.radiowaves.left.and.right.circle.fill",
            accentHex: "#00F0FF",
            updatedAt: Date()
        )
    }

    func normalized() -> UserProfile {
        let cleanNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTags = tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(Self.maxTagCount)

        return UserProfile(
            id: id,
            nickname: cleanNickname.isEmpty ? "Runner" : String(cleanNickname.prefix(24)),
            title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32)),
            statusText: String(statusText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
            tags: Array(cleanTags),
            bio: String(bio.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)),
            avatarSymbol: Self.avatarPresets.contains(avatarSymbol) ? avatarSymbol : Self.avatarPresets[0],
            accentHex: Self.accentPresets.contains(accentHex) ? accentHex : Self.accentPresets[0],
            updatedAt: Date()
        )
    }
}
